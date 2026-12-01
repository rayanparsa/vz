// DiskBuilder.swift
//
// Disk -> storage device configuration. Creates missing disk files.
// An overlay is a DiskImageKit stack: the base stays read-only and writes go
// to disk<N>.overlay.asif. cache: true adds disk<N>.cache.asif on top.

import DiskImageKit
import Foundation
import LabCore
import Virtualization

enum DiskBuilder {
    struct Prepared {
        let device: VZStorageDeviceConfiguration
        let bus: Disk.Bus
        /// Kept alive for the life of the VM. DiskImageKit stacks are opened objects.
        let image: DiskImage?
    }

    @MainActor
    static func prepare(
        _ disk: Disk,
        index: Int,
        node: Node,
        loaded: LoadedLab
    ) throws -> Prepared {
        let lab = loaded.lab
        let file: String
        let size: ByteSize?
        if let path = disk.path {
            file = path
            size = disk.size
        } else if let name = disk.storage, let storage = lab.storages[name] {
            file = storage.path
            size = storage.size
        } else {
            throw RuntimeError.configuration(node: node.name, message: "disks[\(index)] has no file")
        }

        let base = loaded.resolve(file)
        let format = Disk.Format(path: file)
        let readOnly = disk.readOnly || format?.isReadOnlyMedia == true

        if !FileManager.default.fileExists(atPath: base.path) {
            guard let size, !disk.overlay else {
                throw RuntimeError.io("node '\(node.name)': disk file not found: \(base.path)")
            }
            try create(base, format: format, size: size)
        }

        let image: DiskImage?
        let attachment: VZDiskImageStorageDeviceAttachment
        do {
            if disk.overlay {
                let state = loaded.stateDirectory.node(node.name)
                try FileManager.default.createDirectory(at: state.root, withIntermediateDirectories: true)
                let overlay = state.overlay(disk: index)
                let cache = disk.cache ? state.cache(disk: index) : nil
                let stacked = try openStack(
                    base: base,
                    overlay: overlay,
                    cache: cache,
                    readOnly: readOnly,
                    size: size,
                    node: node.name,
                    index: index
                )
                image = stacked
                attachment = try VZDiskImageStorageDeviceAttachment(
                    diskImage: stacked,
                    cachingMode: cachingMode(disk.caching),
                    synchronizationMode: synchronizationMode(disk.sync)
                )
            } else {
                image = nil
                attachment = try VZDiskImageStorageDeviceAttachment(
                    url: base,
                    readOnly: readOnly,
                    cachingMode: cachingMode(disk.caching),
                    synchronizationMode: synchronizationMode(disk.sync)
                )
            }
        } catch let error as RuntimeError {
            throw error
        } catch {
            throw RuntimeError.configuration(
                node: node.name,
                message: "disks[\(index)] \(base.path): \(error.localizedDescription)"
            )
        }

        let device: VZStorageDeviceConfiguration
        switch disk.bus {
        case .virtio: device = VZVirtioBlockDeviceConfiguration(attachment: attachment)
        case .nvme: device = VZNVMExpressControllerDeviceConfiguration(attachment: attachment)
        case .usb: device = VZUSBMassStorageDeviceConfiguration(attachment: attachment)
        }
        return Prepared(device: device, bus: disk.bus, image: image)
    }

    /// Builds the layer stack, bottom to top: base (read-only), optional cache,
    /// overlay (writable). Each layer file only stores its own blocks, so the
    /// stack must always be rebuilt from the base: opening the overlay file on
    /// its own gives an empty disk.
    static func openStack(
        base: URL,
        overlay: URL,
        cache: URL?,
        readOnly: Bool,
        size: ByteSize? = nil,
        node: String = "",
        index: Int = 0
    ) throws -> DiskImage {
        let fm = FileManager.default
        var stack: DiskImage = try DiskImage(opening: .open(url: base, mode: .readOnly))

        // `size` on an overlay disk is the size the guest sees, 10GiB when the lab
        // file has none (Disk.overlaySize). The overlay layer can be larger than the
        // base; the extra space reads as zeros and costs nothing on the Mac until
        // the guest writes to it.
        let bytesPerBlock = stack.blockSize == .bytes4096 ? 4096 : 512
        func blocks(_ size: ByteSize) -> Int {
            Int((size.bytes + UInt64(bytesPerBlock) - 1) / UInt64(bytesPerBlock))
        }
        func bytes(_ blocks: Int) -> ByteSize { ByteSize(bytes: UInt64(blocks * bytesPerBlock)) }

        let existing: DiskImage? =
            fm.fileExists(atPath: overlay.path)
            ? try DiskImage(opening: .open(url: overlay, mode: readOnly ? .readOnly : .readWrite)) : nil
        let wantedBlocks: Int
        switch Disk.overlaySize(
            requested: size.map(blocks),
            base: stack.blockCount,
            current: existing?.blockCount,
            defaultBlocks: blocks(Disk.defaultOverlaySize),
            canGrow: !readOnly
        ) {
        case .blocks(let count):
            wantedBlocks = count
        case .smallerThanBase:
            throw RuntimeError.configuration(
                node: node,
                message:
                    "disks[\(index)]: size \(size.map(\.description) ?? "") is smaller than the base image (\(bytes(stack.blockCount))); an overlay can only be larger"
            )
        case .wouldShrink(let current):
            throw RuntimeError.configuration(
                node: node,
                message:
                    "disks[\(index)]: the disk is already \(bytes(current)); it cannot shrink. Use \(Product.name) node reset \(node) to start over"
            )
        }

        if let cache {
            if fm.fileExists(atPath: cache.path) {
                stack = try stack.appending(DiskImage(opening: .open(url: cache, mode: .readWrite)))
            } else {
                stack = try stack.appending(ASIFCreationConfiguration.layer(url: cache, type: .cache))
            }
        }

        if let layer = existing {
            if layer.blockCount != wantedBlocks {
                guard !readOnly else {
                    throw RuntimeError.configuration(
                        node: node,
                        message: "disks[\(index)]: a read-only disk cannot grow"
                    )
                }
                try layer.truncate(blockCount: wantedBlocks)
            }
            stack = try stack.appending(layer)
        } else {
            stack = try stack.appending(
                ASIFCreationConfiguration.layer(url: overlay, type: .overlay(blockCount: wantedBlocks))
            )
        }
        return stack
    }

    /// Read-only attachment for a seed image (cloud-init).
    @MainActor
    static func seed(_ url: URL) throws -> VZStorageDeviceConfiguration {
        let attachment = try VZDiskImageStorageDeviceAttachment(url: url, readOnly: true)
        return VZVirtioBlockDeviceConfiguration(attachment: attachment)
    }

    static func create(_ url: URL, format: Disk.Format?, size: ByteSize) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        switch format {
        case .raw:
            // Sparse file: takes no space until the guest writes.
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                throw RuntimeError.io("cannot create \(url.path)")
            }
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: size.bytes)
            try handle.close()
        case .asif:
            let megabytes = max(1, size.bytes >> 20)
            try Shell.run(
                "/usr/sbin/diskutil",
                ["image", "create", "blank", "--fs", "none", "--format", "ASIF", "--size", "\(megabytes)M", url.path]
            )
        case .iso, .ipsw, nil:
            throw RuntimeError.io("cannot create \(url.path): only .raw/.img and .asif disks can be created")
        }
    }

    static func cachingMode(_ caching: Disk.Caching) -> VZDiskImageCachingMode {
        switch caching {
        case .automatic: .automatic
        case .cached: .cached
        case .uncached: .uncached
        }
    }

    static func synchronizationMode(_ sync: Disk.Sync) -> VZDiskImageSynchronizationMode {
        switch sync {
        case .full: .full
        case .fsync: .fsync
        case .none: .none
        }
    }
}

/// Runs a command and throws with its output if it fails.
enum Shell {
    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let command = ([tool] + arguments).joined(separator: " ")
            throw RuntimeError.io("\(command) failed (\(process.terminationStatus)): \(output)")
        }
        return output
    }
}
