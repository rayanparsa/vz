<div align="center">

# vz

**Declarative Linux VM and network labs on macOS.**

Describe virtual machines, switches and cables in one YAML file.<br>
`vz up` builds them with Apple's own [Virtualization framework](https://developer.apple.com/documentation/virtualization), in under a second.

[![ci](https://github.com/ryanparsa/vz/actions/workflows/ci.yml/badge.svg)](https://github.com/ryanparsa/vz/actions/workflows/ci.yml)
[![security](https://github.com/ryanparsa/vz/actions/workflows/security.yml/badge.svg)](https://github.com/ryanparsa/vz/actions/workflows/security.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/ryanparsa/vz/badge)](https://scorecard.dev/viewer/?uri=github.com/ryanparsa/vz)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platform: macOS 27, Apple silicon](https://img.shields.io/badge/platform-macOS%2027%20%7C%20Apple%20silicon-lightgrey.svg)

[Install](#install) · [Quick start](#quick-start) · [Documentation](docs/README.md) · [32 example labs](examples/README.md) · [Contributing](docs/CONTRIBUTING.md)

<sub>Built on Apple's <a href="https://developer.apple.com/documentation/virtualization">Virtualization</a> · <a href="https://developer.apple.com/documentation/vmnet">vmnet</a> · <a href="https://developer.apple.com/documentation/DiskImageKit">DiskImageKit</a></sub>

<img src="docs/assets/vz-lab.svg" alt="vz up starts two routers in half a second, vz node ls shows their NICs and addresses as a tree, and vz link down unplugs the cable between them" width="646">

</div>

> [!NOTE]
> vz is young. The lab file format is versioned by macOS release (`schemaVersion: 27`), but commands and output
> can still change between releases. Bug reports and feedback are very welcome.

## Why vz

|                       |                                                                                                                                                                                                   |
|-----------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 🪶 **One tiny binary** | A single 6 MB native arm64 program written in Swift (a 2 MB download). No QEMU, no Docker, no Python, no kernel extensions, no daemon, no root. Only frameworks that ship with macOS: [Virtualization](https://developer.apple.com/documentation/virtualization), [vmnet](https://developer.apple.com/documentation/vmnet) and [DiskImageKit](https://developer.apple.com/documentation/DiskImageKit).              |
| ⚡ **Fast**             | A three-node lab is up in about 0.3 seconds. The guests boot at native speed: Apple silicon virtualization, not emulation.                                                                      |
| 🧩 **Whole labs**      | Not one VM at a time: nodes, NAT and host-only switches, and VM-to-VM cables you can unplug while everything runs. All from one file you can commit, share and review.                           |
| 🪵 **Light**           | Each lab is one small background process. Disks are copy-on-write overlays, so a node costs only the blocks it writes.                                                                         |

## How it works

**1. Describe the lab** in `lab.yaml`:

```yaml
schemaVersion: 27
name: two-routers

nodes:
  - name: r1
    disks: [ { path: ~/.vz/images/debian-13-genericcloud-arm64.raw, overlay: true } ]
    init: ./init/r1
    interfaces:
      - { name: mgmt, attach: switch/mgmt }
      - { name: p2p, attach: link/r1-r2 }

  - name: r2
    disks: [ { path: ~/.vz/images/debian-13-genericcloud-arm64.raw, overlay: true } ]
    init: ./init/r2
    interfaces:
      - { name: mgmt, attach: switch/mgmt }
      - { name: p2p, attach: link/r1-r2 }

links:
  r1-r2: { mtu: 9000 }      # a cable between two NICs

switches:
  mgmt:                     # a vmnet network; the Mac is on it too
    nat4: true
    ipv4Subnet: 10.30.0.0/24
```

**2. Get this topology:**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/two-routers-dark.svg">
    <img src="docs/assets/two-routers-light.svg" width="640" alt="Your Mac is on switch mgmt (10.30.0.0/24, NAT). Routers r1 and r2 each plug their mgmt NIC into the switch, and a cable, link r1-r2 with MTU 9000, joins their p2p NICs.">
  </picture>
</p>

**3. Run it:**

```bash
vz up                    # start everything in the background
vz node ls               # state, MACs and IP addresses of every NIC
vz node console r1       # attach to r1's serial console in a new Terminal window
vz link down r1-r2       # pull the cable while the VMs run
vz down                  # shut everything down
```

Every command ends with the ones worth running next, and every command speaks `--json` for scripts.

## Features

**🌐 Networking**
- NAT or host-only [switches](docs/guides/networking.md#switches) with [DHCP reservations](docs/guides/networking.md#dhcp-reservations), a DNS proxy, IPv6 and [port forwarding](docs/guides/networking.md#port-forwarding).
- [Cables](docs/guides/networking.md#links) between two VMs that carry every frame unchanged, with any MTU from 1280 to 65535.
- [Plug and unplug](docs/guides/networking.md#change-the-wiring-at-runtime) cables and single NICs while the lab runs.

**💽 Disks and images**
- [Pull](docs/guides/images.md#pull-an-image) an official cloud image once; every node boots from a private copy-on-write [overlay](docs/guides/storage.md#overlays), 10 GiB by default, that costs only the blocks it writes.
- [`vz node reset`](docs/guides/managing-labs.md#reset-and-destroy) puts a node back to a clean disk.
- [VirtioFS shared folders](docs/guides/storage.md#shared-folders-virtiofs), NVMe, and [USB disks](docs/guides/storage.md#usb-disks-at-runtime) you can eject and insert.
- [Install from an ISO](docs/guides/storage.md#isos-and-installers) in a graphics window.

**⚙️ First boot**
- Point [`init:`](docs/guides/cloud-init.md) at a `user-data` file or a seed folder and vz builds the cloud-init NoCloud seed disk for you.

**🖥️ Access**
- [`vz node console`](docs/guides/consoles-and-displays.md#serial-console) attaches a Terminal window to a serial console. Recent output is replayed, so the login prompt is already there. Close the window to detach.
- [`vz node display`](docs/guides/consoles-and-displays.md#displays) shows the screen in a window, with keyboard and mouse.
- Saved [console logs](docs/guides/consoles-and-displays.md#console-logs), a shared [clipboard](docs/guides/consoles-and-displays.md#clipboard) and [sound](docs/guides/consoles-and-displays.md#sound).

**🧰 Hardware you can toggle**
- A [memory balloon](docs/guides/managing-labs.md#memory-balloon), [Rosetta](docs/guides/storage.md#rosetta), [nested virtualization](docs/guides/managing-labs.md#nested-virtualization) (M3 and newer) and [Secure Boot](docs/guides/managing-labs.md#secure-boot).
- [macOS guests](docs/guides/images.md#macos-guests) on Apple's Mac machine (`platform: apple`, experimental).

**🤖 Automation**
- Every command speaks [`--json`](docs/guides/automation.md#json-output), and [exit codes](docs/guides/automation.md#exit-codes) are reliable.
- Works well with [Ansible, Terraform and kubectl](docs/guides/automation.md#examples-with-tools).
- Lab files are checked against a [JSON Schema](docs/reference/schema.md) and dozens of [semantic rules](docs/reference/validation.md) before anything starts.

### Mistakes are caught before anything starts

`vz validate` (and `vz up`, which runs it first) reports every problem at once, each with its
place in the file and what to fix:

<img src="docs/assets/vz-validate.svg" alt="vz validate reports an unknown switch 'mgnt' at nodes[1].interfaces[0].attach and an MTU out of range at links.r1-r2.mtu, then lab.yaml has 2 errors" width="461">

## Images straight from the source

`vz image pull` downloads from each distribution's own servers, never from a vz server, and checks
every file against the checksum list the distribution publishes. The pull shows exactly where the
file comes from:

<div align="center">
<img src="docs/assets/vz-image-pull.svg" alt="vz image pull debian-12 downloads from cloud.debian.org, verifies the SHA512 against Debian's SHA512SUMS, unpacks it to a raw disk and prints the line to paste into lab.yaml" width="866">
</div>

Every image in the catalog, with its publisher:

<div align="center">
<img src="docs/assets/vz-image-ls.svg" alt="vz image ls lists cloud disks for Debian, Ubuntu, Fedora, AlmaLinux and Rocky Linux, a Debian installer ISO and the macOS restore image, each with the site it is downloaded from" width="866">
</div>

Any other arm64 UEFI disk or
[installer ISO](docs/guides/storage.md#isos-and-installers) boots too: list it under `disks`.

## How vz compares

vz builds labs: many VMs and the networks between them, from one file. Desktop VM apps and
dev-environment tools are built for one machine at a time. vz is the only tool here that sets up
VMs, networks and VM-to-VM cables from one file on Apple's own Virtualization framework, and lets
you unplug those cables while the VMs run.

|                                                                                 | [vz](docs/README.md) | [Lima](https://lima-vm.io) | [Vagrant](https://www.vagrantup.com) | [VMware](https://www.vmware.com/products/desktop-hypervisor/workstation-and-fusion) | [Parallels](https://www.parallels.com) | [VirtualBox](https://www.virtualbox.org) | [UTM](https://mac.getutm.app) | [QEMU](https://www.qemu.org) | [Tart](https://tart.run) | [Multipass](https://canonical.com/multipass) | [containerlab](https://containerlab.dev) |
|---------------------------------------------------------------------------------|:--------------------:|:--------------------------:|:------------------------------------:|:-----------------------------------------------------------------------------------:|:--------------------------------------:|:----------------------------------------:|:-----------------------------:|:----------------------------:|:------------------------:|:--------------------------------------------:|:----------------------------------------:|
| [Set up networking from a file](docs/guides/networking.md)                      |          ✅          |             ➖             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [Direct VM-to-VM links](docs/guides/networking.md#links)                        |          ✅          |             ❌             |                  ❌                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ✅              |            ❌            |                      ❌                      |                    ✅                    |
| [No root, kernel driver or system daemon](docs/getting-started/installation.md) |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ➖                    |              ✅               |              ➖              |            ✅            |                      ❌                      |                    ❌                    |
| [Set up VMs from a file](docs/reference/lab-file.md#nodes)                      |          ✅          |             ✅             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [Set up storage from a file](docs/guides/storage.md)                            |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [cloud-init built in](docs/guides/cloud-init.md)                                |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ✅                      |                    ❌                    |
| [Apple Virtualization framework](docs/architecture/overview.md)                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ➖                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| [serial console](docs/guides/consoles-and-displays.md#serial-console)           |          ✅          |             ➖             |                  ➖                  |                                         ➖                                          |                   ➖                   |                    ➖                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ➖                    |
| [graphical console](docs/guides/consoles-and-displays.md#displays)              |          ✅          |             ➖             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [Install from an ISO](docs/guides/storage.md#isos-and-installers)               |          ✅          |             ➖             |                  ❌                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [output for scripts](docs/guides/automation.md)                                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ❌               |              ➖              |            ✅            |                      ✅                      |                    ✅                    |
| [macOS guests](docs/guides/images.md#macos-guests)                              |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| Windows guests                                                                  |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ➖                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| x86 guests (emulated)                                                           |          ❌          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| 3D graphics                                                                     |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ❌                    |              ➖               |              ➖              |            ❌            |                      ❌                      |                    ❌                    |
| [Open source](LICENSE)                                                          |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ✅                    |              ✅               |              ✅              |            ➖            |                      ✅                      |                    ✅                    |
| [License](LICENSE)                                                              |      Apache 2.0      |         Apache 2.0         |               BUSL 1.1               |                                     Proprietary                                     |              Proprietary               |                 GPL 3.0                  |          Apache 2.0           |           GPL 2.0            |       Fair Source        |                   GPL 3.0                    |               BSD 3-Clause               |
| Free                                                                            |          ✅          |             ✅             |                  ✅                  |                                         ✅                                          |                   ❌                   |                    ✅                    |              ✅               |              ✅              |            ➖            |                      ✅                      |                    ✅                    |

✅ yes, ➖ partly, with a plugin or provider, or experimental, ❌ no. Checked in November 2026;
[open an issue](https://github.com/ryanparsa/vz/issues) if a cell is out of date.

Another tool is the better fit when you need Windows guests or 3D graphics (VMware Fusion,
Parallels), x86 emulation (UTM, QEMU, Lima), containers on your Mac (Lima), macOS CI runners (Tart) or router images
that ship as containers (containerlab).

## Requirements

| Requirement | Details                                                                                            |
|-------------|----------------------------------------------------------------------------------------------------|
| Mac         | Apple silicon (M1 or newer) with macOS 27 or newer. Nested virtualization needs M3 or newer        |
| Guests      | arm64 systems that boot with UEFI                                                                  |
| Optional    | `qemu-img` (`brew install qemu`) converts qcow2 images faster                                      |

## Install

<details open>
<summary><b>Release tarball</b></summary>

The [latest release](https://github.com/ryanparsa/vz/releases/latest) has a signed arm64
build. These links always point at the newest release:

```bash
curl -fsSL https://github.com/ryanparsa/vz/releases/latest/download/vz-darwin-arm64.tar.gz | sudo tar -xz -C /usr/local
vz --version
```

Run it again to upgrade. To check the download against `checksums.txt` first, see
[Installation](docs/getting-started/installation.md). Scripts can read the newest tag from
[`api.github.com/repos/ryanparsa/vz/releases/latest`](https://api.github.com/repos/ryanparsa/vz/releases/latest):

```bash
curl -fsSL https://api.github.com/repos/ryanparsa/vz/releases/latest | jq -r .tag_name
```

</details>

<details>
<summary><b>From source</b></summary>

```bash
git clone https://github.com/ryanparsa/vz.git
cd vz
make release                 # builds and signs .build/release/vz
sudo make install            # copies to /usr/local/bin and /usr/local/share/vz
```

> [!IMPORTANT]
> Run `make release` as yourself and only `make install` with `sudo`. A build under `sudo` leaves
> root-owned files in `.build` that break every later build.

</details>

See [Installation](docs/getting-started/installation.md) for details and for checking your setup.

## Quick start

```bash
vz image pull debian-13          # download, verify and unpack a Debian cloud disk
mkdir my-lab && cd my-lab
vz init --example 01             # copy the smallest example lab here
vz validate                      # check lab.yaml
vz up                            # start it
vz node ls                       # see its address
ssh lab@10.101.0.11              # password: lab
vz down                          # stop it
```

Lost? Run `vz` on its own for the command menu, or `vz <command> --help` for any command. The
[Quick start guide](docs/getting-started/quick-start.md) walks through each step.

<details>
<summary><b>The command menu</b></summary>
<br>
<img src="docs/assets/vz-help.svg" alt="vz on its own shows the commands grouped as lab, runtime and tool, the options every lab command takes, and four commands to get started" width="760">
</details>

## Documentation

All documentation lives in [`docs/`](docs/README.md). Pick a starting point:

| If you want to...                 | Read                                                                                                                                                   |
|-----------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------|
| Run your first lab                | [Installation](docs/getting-started/installation.md), [Quick start](docs/getting-started/quick-start.md), [Concepts](docs/getting-started/concepts.md) |
| Build network topologies          | [Networking guide](docs/guides/networking.md), [examples](examples/README.md)                                                                          |
| Configure guests at first boot    | [cloud-init guide](docs/guides/cloud-init.md)                                                                                                          |
| Use consoles, logs and screens    | [Consoles and displays](docs/guides/consoles-and-displays.md)                                                                                          |
| Look up a key or a command        | [Lab file reference](docs/reference/lab-file.md), [Schema reference](docs/reference/schema.md), [CLI reference](docs/reference/cli.md)                 |
| Script vz or use it in CI         | [Automation guide](docs/guides/automation.md)                                                                                                          |
| Fix a problem                     | [Troubleshooting](docs/troubleshooting.md), [FAQ](docs/faq.md)                                                                                         |
| Understand the internals          | [Architecture overview](docs/architecture/overview.md)                                                                                                 |
| Contribute                        | [Contributing](docs/CONTRIBUTING.md), [Building and testing](docs/development/building-and-testing.md)                                                 |
| Work on the code with an AI agent | [AGENTS.md](AGENTS.md)                                                                                                                                 |

## Examples

[`examples/`](examples/README.md) holds 32 ready-to-run labs. Each has a `lab.yaml`, a README with
a topology diagram and exercises, and cloud-init files. A few highlights:

| Lab                                                             | What it shows                                            |
|-----------------------------------------------------------------|----------------------------------------------------------|
| [01 Single VM](examples/01-single-vm/)                          | The vz workflow on the smallest possible lab             |
| [10 Install Debian from the ISO](examples/10-debian-installer/) | An installer in a graphics window, then ejecting the ISO |
| [14 OSPF triangle](examples/14-ospf-triangle/)                  | Three FRR routers that route around a broken cable       |
| [18 VLANs and a trunk](examples/18-vlan-trunk/)                 | Router on a stick with a Linux bridge                    |
| [29 Kubernetes with k3s](examples/29-k3s-cluster/)              | A three-node cluster with kubectl from the Mac           |
| [30 Leaf-spine fabric with BGP](examples/30-leaf-spine-bgp/)    | Two spines, two leaves, BGP unnumbered and ECMP          |

```bash
vz init --example ospf-triangle  # copy any example into an empty folder, by number or name
```

## Known limitations

- Apple silicon and macOS 27 only. Guests must be arm64.
- [USB passthrough](docs/guides/managing-labs.md#usb-passthrough) needs a Developer ID signed build with the
  Accessory Access entitlement; the ad-hoc signed release tarball and builds from source cannot claim USB devices.
- Graphics are 2D only, without GPU acceleration.
- vmnet documents a limit of 4 switch NICs per VM and 32 in total; vz warns above it. Links are not limited.

## Contributing

Contributions of every size help: bug reports, testing an image, a new example lab, a docs fix or
code. Start with [CONTRIBUTING.md](docs/CONTRIBUTING.md); `make check` runs what CI runs, without VMs.

- Found a security problem? Please report it privately: see [SECURITY.md](SECURITY.md).
- Everyone in the project follows the [code of conduct](CODE_OF_CONDUCT.md).

## License

vz is licensed under the [Apache License 2.0](LICENSE).
