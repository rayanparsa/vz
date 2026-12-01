// Node.swift
//
// Node model: platform, resources, flags, disks, shares, displays, sound,
// usb, interfaces. `platform` names the machine type; what each platform does
// lives in its adapter (LabOS), so this model knows no operating system.
// Always present without keys: entropy, balloon.

import Foundation

public struct Node: Sendable, Equatable {
    public static let defaultCPUs = 1
    public static let defaultMemory = ByteSize.gibibytes(1)
    /// Used when the lab file has no `displays` key, so `vz node display` works
    /// without planning ahead (an installer ISO draws on the screen).
    /// `displays: []` turns graphics off.
    public static let defaultDisplays = [Display(width: 1280, height: 800)]
    /// The machine type every node gets unless it names another.
    public static let defaultPlatform = "generic"

    public var name: String
    /// Machine type, for example "generic" or "apple". Known names come from
    /// the platform table the CLI is built with.
    public var platform: String
    public var cpus: Int
    public var memory: ByteSize
    public var nestedVirtualization: Bool
    public var secureBoot: Bool
    public var rosetta: Bool
    public var consoleLog: Bool
    public var disks: [Disk]
    /// First-boot data: a user-data file or a seed directory. The platform
    /// decides how it is applied (a cloud-init seed, or a macOS account).
    public var `init`: String?
    public var shares: [Share]
    public var displays: [Display]
    public var clipboard: Bool
    public var sound: Sound?
    public var usb: [USBDevice]
    public var interfaces: [Interface]

    public init(
        name: String,
        platform: String = Node.defaultPlatform,
        cpus: Int = Node.defaultCPUs,
        memory: ByteSize = Node.defaultMemory,
        nestedVirtualization: Bool = false,
        secureBoot: Bool = false,
        rosetta: Bool = false,
        consoleLog: Bool = false,
        disks: [Disk],
        init initPath: String? = nil,
        shares: [Share] = [],
        displays: [Display] = Node.defaultDisplays,
        clipboard: Bool = false,
        sound: Sound? = nil,
        usb: [USBDevice] = [],
        interfaces: [Interface] = []
    ) {
        self.name = name
        self.platform = platform
        self.cpus = cpus
        self.memory = memory
        self.nestedVirtualization = nestedVirtualization
        self.secureBoot = secureBoot
        self.rosetta = rosetta
        self.consoleLog = consoleLog
        self.disks = disks
        self.`init` = initPath
        self.shares = shares
        self.displays = displays
        self.clipboard = clipboard
        self.sound = sound
        self.usb = usb
        self.interfaces = interfaces
    }

    /// Keyboard and pointer are added automatically with a display.
    public var hasGraphics: Bool { !displays.isEmpty }

    public func interface(named name: String) -> Interface? {
        interfaces.first { $0.name == name }
    }
}

extension Node: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, platform, cpus, memory, nestedVirtualization, secureBoot, rosetta, consoleLog
        case disks, `init`, shares, displays, clipboard, sound, usb, interfaces
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        platform = try c.decode(.platform, default: Node.defaultPlatform)
        cpus = try c.decode(.cpus, default: Node.defaultCPUs)
        memory = try c.decode(.memory, default: Node.defaultMemory)
        nestedVirtualization = try c.decode(.nestedVirtualization, default: false)
        secureBoot = try c.decode(.secureBoot, default: false)
        rosetta = try c.decode(.rosetta, default: false)
        consoleLog = try c.decode(.consoleLog, default: false)
        disks = try c.decode([Disk].self, forKey: .disks)
        `init` = try c.decodeIfPresent(String.self, forKey: .`init`)
        shares = try c.decode(.shares, default: [])
        displays = try c.decode(.displays, default: Node.defaultDisplays)
        clipboard = try c.decode(.clipboard, default: false)
        sound = try c.decodeIfPresent(Sound.self, forKey: .sound)
        usb = try c.decode(.usb, default: [])
        interfaces = try c.decode(.interfaces, default: [])
    }
}

/// A VirtioFS share of one folder on the Mac.
public struct Share: Sendable, Equatable {
    public static let reservedTags: Set<String> = ["rosetta"]

    public var tag: String
    public var path: String
    public var readOnly: Bool

    public init(tag: String, path: String, readOnly: Bool = false) {
        self.tag = tag
        self.path = path
        self.readOnly = readOnly
    }
}

extension Share: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case tag, path, readOnly }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tag = try c.decode(String.self, forKey: .tag)
        path = try c.decode(String.self, forKey: .path)
        readOnly = try c.decode(.readOnly, default: false)
    }
}

/// One scanout of the virtio graphics device.
public struct Display: Sendable, Equatable {
    public static let widthRange = 320...8192
    public static let heightRange = 200...8192

    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

extension Display: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case width, height }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
    }
}

/// Virtio sound, always bound to the macOS default devices.
public struct Sound: Sendable, Equatable {
    public var output: Bool
    public var input: Bool

    public init(output: Bool = false, input: Bool = false) {
        self.output = output
        self.input = input
    }

    public var isEnabled: Bool { output || input }
}

extension Sound: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case output, input }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        output = try c.decode(.output, default: false)
        input = try c.decode(.input, default: false)
    }
}

/// A USB device passed through with Accessory Access.
public struct USBDevice: Sendable, Hashable, CustomStringConvertible {
    public var vendorId: UInt16
    public var productId: UInt16

    public init(vendorId: UInt16, productId: UInt16) {
        self.vendorId = vendorId
        self.productId = productId
    }

    /// Parses "0403:6001" as used on the command line.
    public init?(parsing text: String) {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let vendor = UInt16(parts[0], radix: 16), let product = UInt16(parts[1], radix: 16)
        else { return nil }
        self.init(vendorId: vendor, productId: product)
    }

    public var description: String { Self.hex(vendorId) + ":" + Self.hex(productId) }

    static func hex(_ value: UInt16) -> String {
        let text = String(value, radix: 16)
        return String(repeating: "0", count: 4 - text.count) + text
    }
}

extension USBDevice: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case vendorId, productId }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vendorId = try c.decode(USBId.self, forKey: .vendorId).value
        productId = try c.decode(USBId.self, forKey: .productId).value
    }
}

/// Accepts a YAML integer (0x0403 or 1027) or a hex string ("0x0403").
struct USBId: Decodable {
    let value: UInt16

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let number = try? c.decode(Int.self) {
            guard let value = UInt16(exactly: number) else {
                throw invalidValue(decoder, "USB id \(number) is out of range 0...0xffff")
            }
            self.value = value
            return
        }
        let text = try c.decode(String.self)
        guard text.lowercased().hasPrefix("0x"), text.count == 6, let value = UInt16(text.dropFirst(2), radix: 16)
        else {
            throw invalidValue(decoder, "'\(text)' is not a USB id, expected e.g. 0x0403")
        }
        self.value = value
    }
}
