# How vz compares

vz builds networks of full VMs from one file, natively on the Mac. Many tools run one VM well; few describe the switches and cables between them. This page shows where vz fits, and when another tool is the better choice. Click a tool in the table for its section.

## In one sentence

Pick vz when you want a **topology**: several Linux (or macOS) VMs, the networks between them and point-to-point cables, started and stopped as one lab from a file you can commit. Pick something else when you want one desktop VM, Windows, x86 or 3D graphics.

## What vz does that most tools don't

- **Labs, not single VMs.** One file describes many VMs, the switches between them (NAT or host-only, with DHCP reservations, port forwarding and MTU) and point-to-point cables. `vz up` starts all of it; `vz down` stops all of it.
- **Pure upstream images.** `vz image pull` downloads Debian, Ubuntu, Fedora, AlmaLinux, Rocky Linux, CentOS Stream, openSUSE, Alpine and OpenWrt from the projects' own servers and checks them against their published checksums. Talos Linux comes from the Talos image factory and is checked against a digest pinned in vz, because that factory does not publish a checksum list. macOS comes from Apple's own restore image. Nothing is repackaged or hosted by a third party.
- **Live wiring.** Unplug and replug a cable or a NIC while the VMs run, the way you would pull a cable from a real switch.
- **Instant reset.** Every node boots from a copy-on-write overlay of a shared, read-only image. `vz node reset` gives back a clean disk.
- **First boot from a folder.** A cloud-init seed per node configures the guest. On macOS guests the same file creates the user account and turns on SSH.
- **Checked before anything starts.** The lab file is checked against a JSON Schema and dozens of rules, each with the exact path and how to fix it.
- **Native and small.** One 6 MB binary on Apple's Virtualization, vmnet and DiskImageKit. No QEMU, no root, no daemon, no kernel extension.
- **Made for scripts.** Every command speaks `--json` and returns reliable exit codes.

## Feature table

|                                                                                 | [vz](../README.md) | [Lima](#vz-vs-lima) | [Vagrant](#vz-vs-vagrant) | [VMware](#vz-vs-vmware-fusion) | [Parallels](#vz-vs-parallels-desktop) | [VirtualBox](#vz-vs-virtualbox) | [UTM](#vz-vs-utm) | [QEMU](#vz-vs-qemu) | [Tart](#vz-vs-tart) | [Multipass](#vz-vs-multipass) | [containerlab](#vz-vs-containerlab) |
|---------------------------------------------------------------------------------|:--------------------:|:--------------------------:|:------------------------------------:|:-----------------------------------------------------------------------------------:|:--------------------------------------:|:----------------------------------------:|:-----------------------------:|:----------------------------:|:------------------------:|:--------------------------------------------:|:----------------------------------------:|
| [networking from a file](../guides/networking.md)                      |          ✅          |             ➖             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [VM-to-VM links](../guides/networking.md#links)                        |          ✅          |             ❌             |                  ❌                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ✅              |            ❌            |                      ❌                      |                    ✅                    |
| [No root, kernel driver or system daemon](../getting-started/installation.md) |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ➖                    |              ✅               |              ➖              |            ✅            |                      ❌                      |                    ❌                    |
| [VMs from a file](../reference/lab-file.md#nodes)                      |          ✅          |             ✅             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [storage from a file](../guides/storage.md)                            |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [cloud-init](../guides/cloud-init.md)                                |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ✅                      |                    ❌                    |
| [Apple Virtualization framework](../architecture/overview.md)                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ➖                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| [serial console](../guides/consoles-and-displays.md#serial-console)           |          ✅          |             ➖             |                  ➖                  |                                         ➖                                          |                   ➖                   |                    ➖                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ➖                    |
| [graphical console](../guides/consoles-and-displays.md#displays)              |          ✅          |             ➖             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [ISO installer](../guides/storage.md#isos-and-installers)               |          ✅          |             ➖             |                  ❌                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [json output](../guides/automation.md)                                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ❌               |              ➖              |            ✅            |                      ✅                      |                    ✅                    |
| [macOS guests](../guides/images.md#macos-guests)                              |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| Windows guests                                                                  |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ➖                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| x86 guests (emulated)                                                           |          ❌          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| 3D graphics                                                                     |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ❌                    |              ➖               |              ➖              |            ❌            |                      ❌                      |                    ❌                    |
| [License](../../LICENSE)                                                              |      Apache 2.0      |         Apache 2.0         |               BUSL 1.1               |                                     Proprietary                                     |              Proprietary               |                 GPL 3.0                  |          Apache 2.0           |           GPL 2.0            |       Fair Source        |                   GPL 3.0                    |               BSD 3-Clause               |
| Free                                                                            |          ✅          |             ✅             |                  ✅                  |                                         ✅                                          |                   ❌                   |                    ✅                    |              ✅               |              ✅              |            ➖            |                      ✅                      |                    ✅                    |

## vz vs containerlab

[containerlab](https://containerlab.dev) is the closest idea: a YAML topology of nodes and the links between them. Its nodes are containers (network OS images such as Nokia SR Linux or Arista cEOS), or VMs wrapped in containers. It runs on Linux with Docker.

- **Both:** a topology from one file, point-to-point links, a CLI built for labs.
- **vz:** every node is a full VM with its own kernel, so you can load modules, run systemd and test the real OS you deploy. It runs natively on macOS on any M1 or newer, without root. It also has managed switches with NAT, DHCP reservations and port forwarding, and macOS guests.
- **containerlab:** a large catalog of vendor network OS images, and many nodes per host, because containers are lighter than VMs. On a Mac it runs inside a Linux VM, and VM-based nodes there need nested virtualization (M3 or newer) ([containerlab on macOS](https://containerlab.dev/macos/)).
- **Pick containerlab when** you need vendor router images, or dozens of nodes on one host.

## vz vs Lima

[Lima](https://lima-vm.io) starts Linux VMs from a YAML file, mainly to run containers (Docker, containerd) on a Mac. It is the engine behind Colima and Rancher Desktop, and uses Apple's Virtualization framework by default.

- **Both:** VMs and storage from a file, cloud-init, upstream cloud images, Apple Virtualization, JSON output.
- **vz:** a lab is many VMs plus the networks between them, in one file and one command. Each switch is its own network with its own subnet, DHCP reservations and port forwarding, and cables join two VMs directly, even while they run. vmnet networks need no root helper. macOS guests too.
- **Lima:** one well-integrated VM per instance, with your home folder and ports forwarded automatically, and x86 guests through QEMU. Several VMs share one flat network ([user-v2](https://lima-vm.io/docs/config/network/user-v2/)); vmnet networks need a root helper.
- **Pick Lima when** you want one Linux VM for development or for containers.

## vz vs Tart

[Tart](https://tart.run) runs macOS and Linux VMs on Apple's Virtualization framework, built for CI. VMs are pushed to and pulled from OCI registries, mostly as prebuilt images published by its authors.

- **Both:** Apple Virtualization, no root, macOS guests, serial and graphical consoles, JSON output.
- **vz:** official images straight from Debian, Ubuntu, Fedora, AlmaLinux, Rocky Linux, CentOS, openSUSE, Alpine, OpenWrt, Talos and Apple, verified on download, instead of prebuilt third-party images. Cloud-init for first boot. Several VMs, their switches and cables in one file. Apache 2.0.
- **Tart:** a registry workflow (pull, push, share VM images), CI integrations and a fleet orchestrator. One VM per command, with no topology. Fair Source license: free below a usage limit.
- **Pick Tart when** you run macOS or Linux CI jobs in VMs and want to share images through a registry.

## vz vs Vagrant

[Vagrant](https://www.vagrantup.com) describes VMs in a Ruby `Vagrantfile` and drives a hypervisor through providers (VirtualBox, VMware, Parallels, libvirt and others).

- **Both:** VMs and private networks from a file.
- **vz:** a plain YAML file checked against a JSON Schema before anything starts, official upstream images instead of community boxes (few of which are arm64), cloud-init, VM-to-VM cables you can unplug live, and labs that start in under a second. One binary: no Ruby, no provider plugin. Apache 2.0.
- **Vagrant:** works across hypervisors and operating systems, with a large ecosystem of boxes and plugins. It needs a provider, which brings its own drivers. BUSL 1.1 license.
- **Pick Vagrant when** your team already has Vagrantfiles, or needs the same workflow on Windows and Linux hosts.

## vz vs UTM

[UTM](https://mac.getutm.app) is a Mac app for running VMs, built on QEMU and Apple's Virtualization framework.

- **Both:** Apple Virtualization, no root, macOS guests, serial and graphical consoles, ISO installers.
- **vz:** VMs, networks and cables are a text file you commit, review and run, not settings in an app. Official images are pulled and verified for you, cloud-init configures them, copy-on-write overlays reset them, and every command has `--json`. Many VMs start together as one lab.
- **UTM:** a friendly app with a window per VM, Windows guests and x86 emulation through QEMU. Networks are set up per VM in the app.
- **Pick UTM when** you want desktop VMs, Windows or x86.

## vz vs QEMU

[QEMU](https://www.qemu.org) emulates and virtualizes almost any machine. On a Mac it uses Apple's Hypervisor framework for speed.

- **Both:** VM-to-VM links (QEMU through socket network backends), serial and graphical consoles, ISO installers.
- **vz:** one short file instead of long command lines, managed switches with DHCP, NAT and port forwarding, official images and overlays, state per lab, and a background process that keeps the lab running after the terminal closes. Uses Apple's own Virtualization framework.
- **QEMU:** any architecture, any device, Windows and x86 guests. You assemble networking, disks and the lifecycle yourself.
- **Pick QEMU when** you need another architecture or a device only QEMU emulates.

## vz vs Multipass

[Multipass](https://canonical.com/multipass) from Canonical starts Ubuntu VMs with one command, configured by cloud-init.

- **Both:** cloud-init, official upstream images, JSON output.
- **vz:** Debian, Ubuntu, Fedora, AlmaLinux, Rocky Linux, CentOS Stream, openSUSE, Alpine, OpenWrt, Talos and macOS, not only Ubuntu. Labs of several VMs with their switches and cables, serial and graphical consoles, and no root service.
- **Multipass:** the quickest way to an Ubuntu VM, on macOS, Windows and Linux. It runs a background service with root privileges.
- **Pick Multipass when** you want a throwaway Ubuntu VM and nothing else.

## vz vs Parallels Desktop

[Parallels Desktop](https://www.parallels.com) is a commercial desktop virtualization app for the Mac.

- **Both:** graphical consoles, ISO installers, macOS guests, JSON output (`prlctl`).
- **vz:** labs from a file, VM-to-VM cables, official images with cloud-init, copy-on-write resets, no root and no system components. Free and open source.
- **Parallels:** Windows guests with 3D graphics and deep Mac integration (shared apps, clipboard, drag and drop). Paid subscription; installs system components.
- **Pick Parallels when** you run Windows desktop apps on your Mac.

## vz vs VMware Fusion

[VMware Fusion](https://www.vmware.com/products/desktop-hypervisor/workstation-and-fusion) is a desktop hypervisor for the Mac, free to use.

- **Both:** graphical consoles, ISO installers.
- **vz:** labs from a file, VM-to-VM cables, official images with cloud-init, macOS guests, `--json`, no root and no system components.
- **Fusion:** Windows guests with 3D graphics, a familiar desktop app, and compatibility with VMware Workstation and ESXi tooling. Installs privileged system components.
- **Pick Fusion when** you need Windows with 3D, or VMs that move between Fusion and Workstation.

## vz vs VirtualBox

[VirtualBox](https://www.virtualbox.org) is a cross-platform desktop hypervisor that recently gained Apple silicon support.

- **Both:** graphical consoles, ISO installers.
- **vz:** labs from a file, VM-to-VM cables, official images with cloud-init, macOS guests and `--json`, on Apple's own Virtualization framework. No root.
- **VirtualBox:** the same app on Windows, Linux and macOS hosts, with a long history and many guides. On Apple silicon it runs arm64 guests only, and that support is new.
- **Pick VirtualBox when** you need the same VMs on several host operating systems.

## What vz does not do

- **Windows guests.** Apple's generic machine lacks what Windows needs to boot. See [issue #27](https://github.com/rayanparsa/vz/issues/27).
- **x86 guests.** vz runs arm64 guests only. Linux guests can still run x86 programs with [Rosetta](../guides/storage.md#rosetta).
- **3D graphics.** Virtualization offers 2D graphics to Linux guests, so desktops render in software.
- **Older Macs.** vz needs Apple silicon and macOS 27, because it uses APIs that are new in macOS 27.

## See also

- [Concepts](concepts.md): labs, nodes, switches, links and state
- [Quick start](quick-start.md)
- [FAQ](../faq.md)
