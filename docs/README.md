# vz documentation

vz builds Linux VM and network labs on macOS from one YAML file. These pages cover
everything from your first lab to the internals. Use the outline button at the top of any page on
GitHub to jump between sections.

## Start here

Deciding whether vz fits? Read [How vz compares](getting-started/comparison.md).

New to vz? Read these three in order.

1. [Installation](getting-started/installation.md): requirements, installing, checking your setup.
2. [Quick start](getting-started/quick-start.md): pull an image, run a lab, log in, clean up.
3. [Concepts](getting-started/concepts.md): labs, nodes, switches, links, images and state, and
   how they fit together.

## Guides

Task-oriented pages. Each one explains a topic with complete, copy-pasteable examples.

| Guide | Covers |
|---|---|
| [Images](guides/images.md) | Pulling cloud disks and installer ISOs, the shipped images, bringing your own |
| [cloud-init](guides/cloud-init.md) | Users, packages and network configuration at first boot |
| [Networking](guides/networking.md) | Switches, links, DHCP reservations, addresses, port forwarding, cabling at runtime |
| [Storage](guides/storage.md) | Disks, overlays, storages, USB media, shared folders |
| [Consoles and displays](guides/consoles-and-displays.md) | Serial consoles, console logs, graphics windows, clipboard, sound |
| [Managing labs](guides/managing-labs.md) | The lab lifecycle, controlling nodes, memory, USB passthrough |
| [Automation](guides/automation.md) | JSON output, scripting, Ansible, Terraform, kubectl, CI |

## Reference

Complete and exact. Use these when you need to look something up.

| Reference | Covers |
|---|---|
| [CLI](reference/cli.md) | Every command, argument and flag, and their JSON output |
| [Lab file](reference/lab-file.md) | Every key of `lab.yaml`, with types, defaults and constraints |
| [Schema](reference/schema.md) | Every object and field of `lab.yaml` in tables, generated from the JSON Schema |
| [Validation](reference/validation.md) | Every error and warning `vz validate` can report |
| [Files and environment](reference/files-and-environment.md) | `~/.vz`, the state directory, environment variables |

## Help

- [Troubleshooting](troubleshooting.md): common error messages and how to fix them.
- [FAQ](faq.md): short answers to common questions.
- [Example labs](../examples/README.md): 34 labs to run, read and copy.

## For contributors

| Page | Covers |
|---|---|
| [Contributing](CONTRIBUTING.md) | How to report bugs, propose changes and open pull requests |
| [Architecture overview](architecture/overview.md) | Layers, processes and how `vz up` works |
| [Control protocol](architecture/control-protocol.md) | The JSON protocol between the CLI and the lab process |
| [VM assembly](architecture/vm-assembly.md) | Machine parts, platforms, image makers and the image pipeline |
| [Building and testing](development/building-and-testing.md) | Make targets, signing, test suites |
| [Adding an OS image](development/adding-an-os-image.md) | Writing a new image maker |
| [Adding a platform](development/adding-a-platform.md) | Supporting a new machine type |
| [Adding a lab file key](development/adding-a-lab-file-key.md) | Extending the lab file format |
| [Writing examples](development/writing-examples.md) | Conventions for example labs |
| [Releasing](development/releasing.md) | Tagging a release |

AI coding agents should also read [AGENTS.md](../AGENTS.md) at the repository root.

## Find a page by goal

<details>
<summary>I want to...</summary>

| Goal | Page |
|---|---|
| Give a VM internet access | [Networking: switches](guides/networking.md) |
| Connect two VMs with a cable | [Networking: links](guides/networking.md) |
| Give a VM a fixed IP address | [Networking: DHCP reservations](guides/networking.md) |
| Reach a VM's web server from my Mac's browser | [Networking: port forwarding](guides/networking.md) |
| Create a user and install packages | [cloud-init](guides/cloud-init.md) |
| Share a folder from my Mac | [Storage: shared folders](guides/storage.md) |
| Add a second disk | [Storage](guides/storage.md) |
| Install an OS from an ISO | [Images](guides/images.md), [example 10](../examples/10-debian-installer/) |
| Run a desktop | [Consoles and displays](guides/consoles-and-displays.md), [example 09](../examples/09-linux-desktop/) |
| Start over with a clean disk | [Managing labs: reset](guides/managing-labs.md) |
| Read a VM's boot messages | [Consoles and displays: console logs](guides/consoles-and-displays.md) |
| Use vz from a script | [Automation](guides/automation.md) |
| Keep lab state somewhere else | [Files and environment](reference/files-and-environment.md) |

</details>
