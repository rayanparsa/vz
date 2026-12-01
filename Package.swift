// swift-tools-version: 6.2
import PackageDescription

// The product name appears here twice (package and executable). Everything
// else that shows it is built from Sources/LabCore/Product.swift; keep them in
// step. Product.resourceBundle is "<package name>_CLI.bundle".
let package = Package(
    name: "vz",
    platforms: [
        .macOS("27.0")
    ],
    products: [
        .executable(name: "vz", targets: ["CLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
        .package(url: "https://github.com/tuist/Noora", from: "0.57.0"),
    ],
    targets: [
        // Layers, each depending only on the ones below it:
        //   CLI         composition root: wires image makers, fetcher and platforms
        //   LabOS       platforms (one per machine type) and image makers (one per image)
        //   LabRuntime  the engine: builds VMs from parts, knows no OS
        //   LabImages   download, verify, unpack; knows no OS and no lab
        //   LabCore     model, lab file, validation, state, product names

        // CLI: argument parsing, output, and the composition root.
        .executableTarget(
            name: "CLI",
            dependencies: [
                "LabCore",
                "LabImages",
                "LabRuntime",
                "LabOS",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Noora", package: "Noora"),
            ],
            resources: [
                .copy("Resources/27.json"),
                .copy("Resources/examples"),
            ]
        ),

        // Model, YAML loading, validation, state directory. No Apple VM APIs.
        .target(
            name: "LabCore",
            dependencies: [
                .product(name: "Yams", package: "Yams")
            ]
        ),

        // Download, checksum and unpack services. No dependencies on the other layers.
        .target(name: "LabImages"),

        // Platforms: what each machine type needs (generic UEFI, Apple).
        // Image makers: how each catalog image is fetched and prepared.
        .target(
            name: "LabOS",
            dependencies: [
                "LabCore", "LabImages", "LabRuntime",
                .product(name: "Yams", package: "Yams"),
            ]
        ),

        // The engine: Virtualization, vmnet and DiskImageKit. Knows no OS.
        .target(
            name: "LabRuntime",
            dependencies: ["LabCore"],
            linkerSettings: [
                .linkedFramework("Virtualization"),
                .linkedFramework("vmnet"),
                .linkedFramework("DiskImageKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("AccessoryAccess"),
            ]
        ),

        .testTarget(
            name: "LabCoreTests",
            dependencies: ["LabCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "LabImagesTests",
            dependencies: ["LabImages"]
        ),
        .testTarget(
            name: "LabOSTests",
            dependencies: ["LabOS", "LabCore", "LabImages", "LabRuntime"]
        ),
        .testTarget(
            name: "LabRuntimeTests",
            dependencies: ["LabRuntime"]
        ),
    ]
)
