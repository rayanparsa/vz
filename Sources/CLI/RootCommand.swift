import ArgumentParser
import LabCore

/// Commands for the whole lab are top level (`vz up`). Everything inside
/// a lab is noun first (`vz node console vm1`); each noun is one group
/// below, and the leaves live in Commands/.
struct RootCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "\(Product.name)",
        abstract: "Declarative Linux VM and network labs on macOS.",
        version: Product.fullVersion,
        subcommands: [
            // internal, hidden from help
            RunLab.self, ConsoleAttach.self,
        ],
        groupedSubcommands: [
            CommandGroup(
                name: "Lab",
                subcommands: [
                    Init.self, Validate.self, Up.self, Down.self, Destroy.self,
                    List.self, Topology.self, Shutdown.self,
                ]
            ),
            CommandGroup(
                name: "Runtime",
                subcommands: [
                    NodeCommand.self, LinkCommand.self, PortCommand.self, MediaCommand.self, USBCommand.self,
                ]
            ),
            CommandGroup(
                name: "Tool",
                subcommands: [ImageCommand.self, Clean.self, Schema.self, Completion.self, Version.self]
            ),
        ]
    )
}

/// `vz node ...`: one or more VMs of a running lab.
struct NodeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "node",
        abstract: "Inspect, control and open the nodes (VMs) of a lab.",
        subcommands: [
            Status.self, Stop.self, Restart.self, Pause.self, Resume.self, Reset.self,
            Console.self, Display.self, Logs.self, Memory.self,
        ]
    )
}
