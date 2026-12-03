// Completion.swift
//
// `vz completion zsh|bash|fish` prints the shell completion script, and the
// custom completions its arguments use. The shell runs the binary on every
// TAB: candidates come from the lab file, the image catalog or the bundled
// examples, never from the lab process or the network.

import ArgumentParser
import Foundation
import LabCore

struct Completion: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print the shell completion script for zsh, bash or fish.",
        discussion: """
            The release tarball and make install already install the zsh and bash scripts.
            For another prefix or for fish, save the script where the shell looks:

            \(Product.name) completion zsh > ~/.zfunc/_\(Product.name)  and add ~/.zfunc to fpath in ~/.zshrc
            \(Product.name) completion bash > ~/.local/share/bash-completion/completions/\(Product.name)
            \(Product.name) completion fish > ~/.config/fish/completions/\(Product.name).fish
            """
    )

    enum Shell: String, CaseIterable, ExpressibleByArgument {
        case zsh, bash, fish

        var completionShell: CompletionShell {
            switch self {
            case .zsh: .zsh
            case .bash: .bash
            case .fish: .fish
            }
        }
    }

    @Argument(help: "The shell to print the script for.") var shell: Shell

    func run() throws {
        print(RootCommand.completionScript(for: shell.completionShell))
    }
}

extension CompletionKind {
    /// Node names from the lab file.
    static var nodes: CompletionKind { .custom { words, _, _ in LabCompletion.nodes(in: words) } }

    /// Link names from the lab file.
    static var links: CompletionKind { .custom { words, _, _ in LabCompletion.links(in: words) } }

    /// `node/interface` from the lab file.
    static var ports: CompletionKind { .custom { words, _, _ in LabCompletion.ports(in: words) } }

    /// Catalog image names and aliases of the kind on the command line.
    static var images: CompletionKind {
        .custom { words, _, _ in Composition.images.names(LabCompletion.imageKind(in: words)) }
    }

    /// Bundled example folders or names.
    static var examples: CompletionKind {
        .custom { _, _, prefix in LabCompletion.examples(folders: BundledFiles.exampleFolders(), prefix: prefix) }
    }
}
