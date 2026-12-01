// USBAccess.swift
//
// USB passthrough uses Accessory Access (macOS 27). The binary must be
// signed with com.apple.developer.accessory-access.usb. Ad-hoc signing
// cannot hold that entitlement, and the framework expects an app that can
// show its permission UI. Failures say so.

import AccessoryAccess
import Foundation
import LabCore
import Virtualization

enum USBAccess {
    static func configurations(for wanted: [USBDevice]) async throws -> [USBDevice: VZUSBPassthroughDeviceConfiguration]
    {
        let unique = Array(Set(wanted))
        guard !unique.isEmpty else { return [:] }
        let accessories = try await connected(matching: unique)
        var result: [USBDevice: VZUSBPassthroughDeviceConfiguration] = [:]
        for device in unique {
            guard let accessory = accessories[device] else {
                throw RuntimeError.io(
                    "USB device \(device) is not connected. Plug it in, or remove it from the node's usb list."
                )
            }
            result[device] = VZUSBPassthroughDeviceConfiguration(device: accessory)
        }
        return result
    }

    static func configuration(for device: USBDevice) async throws -> VZUSBPassthroughDeviceConfiguration {
        let found = try await configurations(for: [device])
        guard let config = found[device] else {
            throw RuntimeError.io("USB device \(device) is not connected")
        }
        return config
    }

    private static func connected(matching wanted: [USBDevice]) async throws -> [USBDevice: AAUSBAccessory] {
        let listener = USBListener()
        do {
            let found = try await listener.claim(wanted)
            await listener.unregister()
            return found
        } catch {
            await listener.unregister()
            throw RuntimeError.io(explain(error))
        }
    }

    static func explain(_ error: Error) -> String {
        "USB passthrough failed: \(error.localizedDescription). "
            + "This needs the entitlement com.apple.developer.accessory-access.usb and a Developer ID signature. "
            + "Ad-hoc signing cannot claim USB accessories, and Accessory Access expects an app that can show a permission dialog."
    }
}

private final class USBListener: NSObject, AAUSBAccessoryListener, @unchecked Sendable {
    func claim(_ wanted: [USBDevice]) async throws -> [USBDevice: AAUSBAccessory] {
        try await withCheckedThrowingContinuation { continuation in
            AAUSBAccessoryManager.shared.registerListener(self, matchingCriteria: []) { accessories, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let wantedSet = Set(wanted)
                var found: [USBDevice: AAUSBAccessory] = [:]
                for accessory in accessories {
                    guard let id = USBListener.identity(accessory.deviceDescriptorData), wantedSet.contains(id) else {
                        continue
                    }
                    found[id] = accessory
                }
                continuation.resume(returning: found)
            }
        }
    }

    func unregister() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            AAUSBAccessoryManager.shared.unregisterListener(self) {
                continuation.resume()
            }
        }
    }

    static func identity(_ data: Data) -> USBDevice? {
        guard data.count >= 12 else { return nil }
        let vendor = UInt16(data[8]) | (UInt16(data[9]) << 8)
        let product = UInt16(data[10]) | (UInt16(data[11]) << 8)
        return USBDevice(vendorId: vendor, productId: product)
    }
}
