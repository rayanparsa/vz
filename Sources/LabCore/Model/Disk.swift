// Disk.swift
//
// Disk model: bus, path or storage, size, overlay, cache, caching, sync.

import Foundation

public struct Disk: Sendable, Equatable {
    public enum Bus: String, Sendable, Decodable, CaseIterable {
        /// VZVirtioBlockDeviceConfiguration, /dev/vdX in the guest.
        case virtio
        /// VZNVMExpressControllerDeviceConfiguration, /dev/nvmeXn1.
        case nvme
        /// VZUSBMassStorageDeviceConfiguration, removable at runtime.
        case usb
    }

    /// VZDiskImageCachingMode
    public enum Caching: String, Sendable, Decodable, CaseIterable {
        case automatic, cached, uncached
    }

    /// VZDiskImageSynchronizationMode
    public enum Sync: String, Sendable, Decodable, CaseIterable {
        case full, fsync, none
    }

    /// Image format, inferred from the file extension.
    public enum Format: String, Sendable {
        case asif, raw, iso
        /// A macOS restore image: installer media for the apple platform,
        /// read by its installer, never attached to the VM as a disk.
        case ipsw

        public init?(path: String) {
            switch (path as NSString).pathExtension.lowercased() {
            case "asif": self = .asif
            case "raw", "img": self = .raw
            case "iso": self = .iso
            case "ipsw": self = .ipsw
            default: return nil
            }
        }

        /// False for files a platform reads itself instead of the VM (an IPSW).
        public var isAttachable: Bool { self != .ipsw }

        /// True for files that are only ever read: ISOs and IPSWs.
        public var isReadOnlyMedia: Bool { self == .iso || self == .ipsw }
    }

    /// The file's format, when the disk names a file by path.
    public var format: Format? { path.flatMap(Format.init(path:)) }

    public var bus: Bus
    public var path: String?
    public var storage: String?
    public var size: ByteSize?
    public var readOnly: Bool
    public var overlay: Bool
    public var cache: Bool
    public var caching: Caching
    public var sync: Sync
    /// Only for USB disks. nil when not written in the file.
    public var connected: Bool?

    public init(
        bus: Bus = .virtio,
        path: String? = nil,
        storage: String? = nil,
        size: ByteSize? = nil,
        readOnly: Bool = false,
        overlay: Bool = false,
        cache: Bool = false,
        caching: Caching = .automatic,
        sync: Sync = .full,
        connected: Bool? = nil
    ) {
        self.bus = bus
        self.path = path
        self.storage = storage
        self.size = size
        self.readOnly = readOnly
        self.overlay = overlay
        self.cache = cache
        self.caching = caching
        self.sync = sync
        self.connected = connected
    }

    public var isConnectedAtBoot: Bool { connected ?? true }
}

extension Disk: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case bus, path, storage, size, readOnly, overlay, cache, caching, sync, connected
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bus = try c.decode(.bus, default: .virtio)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        storage = try c.decodeIfPresent(String.self, forKey: .storage)
        size = try c.decodeIfPresent(ByteSize.self, forKey: .size)
        readOnly = try c.decode(.readOnly, default: false)
        overlay = try c.decode(.overlay, default: false)
        cache = try c.decode(.cache, default: false)
        caching = try c.decode(.caching, default: .automatic)
        sync = try c.decode(.sync, default: .full)
        connected = try c.decodeIfPresent(Bool.self, forKey: .connected)
    }
}
