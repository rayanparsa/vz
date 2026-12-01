// RuntimeError.swift
//
// Errors raised while turning a lab into running VMs.

import Foundation

public enum RuntimeError: Error, CustomStringConvertible {
    /// A vmnet call failed.
    case vmnet(String, status: UInt32)
    /// A file or process operation failed.
    case io(String)
    /// The Virtualization framework rejected the configuration.
    case configuration(node: String, message: String)
    /// The host cannot run this lab (missing feature, wrong chip, ...).
    case host(String)

    public var description: String {
        switch self {
        case .vmnet(let what, let status):
            "vmnet: \(what) failed: \(Self.vmnetStatus(status))"
        case .io(let message):
            message
        case .configuration(let node, let message):
            "node '\(node)': \(message)"
        case .host(let message):
            message
        }
    }

    /// vmnet_return_t values, with a hint for the common causes.
    static func vmnetStatus(_ status: UInt32) -> String {
        switch status {
        case 1001: "general failure (VMNET_FAILURE); another running lab may already use this subnet"
        case 1002:
            "out of resources (VMNET_MEM_FAILURE); another lab may use this subnet, or a lab that just stopped has not released it yet: wait a few seconds and retry"
        case 1003: "invalid argument (VMNET_INVALID_ARGUMENT)"
        case 1004: "setup incomplete (VMNET_SETUP_INCOMPLETE)"
        case 1005: "access denied (VMNET_INVALID_ACCESS); check the binary is signed with its entitlements"
        case 1009: "Internet Sharing is busy (VMNET_SHARING_SERVICE_BUSY); another switch may use this subnet"
        case 1010: "not authorized (VMNET_NOT_AUTHORIZED)"
        default: "status \(status)"
        }
    }
}

/// User-facing text for any error the lab process reports over the socket.
public func runtimeMessage(_ error: Error) -> String {
    if let error = error as? RuntimeError { return error.description }
    return error.localizedDescription
}
