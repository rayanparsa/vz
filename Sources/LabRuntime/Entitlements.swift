// Entitlements.swift
//
// Virtualization and vmnet fail with unrelated-looking errors (for example
// VMNET_MEM_FAILURE) when the binary lacks its entitlement. Check it first and
// say what is wrong.

import Foundation
import Security
import LabCore

public enum Entitlements {
    public static let virtualization = "com.apple.security.virtualization"

    /// True when the running binary is signed with `name` set to true.
    public static func has(_ name: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, name as CFString, nil)
        return (value as? Bool) == true
    }

    public static func requireVirtualization() throws {
        guard has(virtualization) else {
            throw RuntimeError.host(
                "this \(Product.name) binary is not signed with the \(virtualization) entitlement, "
                    + "so it cannot start VMs or switches. Rebuild with: make build"
            )
        }
    }
}
