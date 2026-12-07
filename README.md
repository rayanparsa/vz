<div align="center">

# vz

**Network labs on your Mac, from one YAML file.**

Real VMs, the switches between them and cables you can pull.<br>
Native on Apple silicon: `vz up` starts the whole lab in under a second.

[![ci](https://github.com/rayanparsa/vz/actions/workflows/ci.yml/badge.svg)](https://github.com/rayanparsa/vz/actions/workflows/ci.yml)
[![security](https://github.com/rayanparsa/vz/actions/workflows/security.yml/badge.svg)](https://github.com/rayanparsa/vz/actions/workflows/security.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/rayanparsa/vz/badge)](https://scorecard.dev/viewer/?uri=github.com/rayanparsa/vz)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platform: macOS 27, Apple silicon](https://img.shields.io/badge/platform-macOS%2027%20%7C%20Apple%20silicon-lightgrey.svg)

[Website](https://rayanparsa.github.io/vz/) · [Install](#install) · [Quick start](#quick-start-guide) · [Documentation](docs/README.md) · [35 example labs](examples/README.md) · [Contributing](docs/CONTRIBUTING.md)

<sub>Built on Apple's <a href="https://developer.apple.com/documentation/virtualization">
Virtualization</a> · <a href="https://developer.apple.com/documentation/vmnet">
vmnet</a> · <a href="https://developer.apple.com/documentation/DiskImageKit">DiskImageKit</a></sub>

<img src="docs/assets/vz-lab.svg" alt="vz up starts two routers in half a second, vz node ls shows their NICs and addresses as a tree, and vz link down unplugs the cable between them" width="646">

</div>

> [!NOTE]
> vz is young. The lab file format is versioned by macOS release (`schemaVersion: 27`), but commands and output
> can still change between releases. Bug reports and feedback are very welcome.

## Fast, Native, Small

|                     |                                                                                                                                                                                                                                                                                                                                                                                                        |
|---------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **One tiny binary** | A single 6 MB native arm64 program written in Swift (a 2 MB download). No QEMU, no Docker, no Python, no kernel extensions, no daemon, no root. Only frameworks that ship with macOS: [Virtualization](https://developer.apple.com/documentation/virtualization), [vmnet](https://developer.apple.com/documentation/vmnet) and [DiskImageKit](https://developer.apple.com/documentation/DiskImageKit). |
| **Fast**            | Three VMs start in about 0.6 seconds on an M3 Pro (until `vz up` returns; the guests then boot).                                                                                                                                                                                                                                                                                                        |
| **Whole labs**      | Not one VM at a time: nodes, NAT and host-only switches, and VM-to-VM cables you can unplug while everything runs. All from one file you can commit, share and review.                                                                                                                                                                                                                                 |
| **Light**           | Each lab is one small background process. Disks are copy-on-write overlays, so a node costs only the blocks it writes.                                                                                                                                                                                                                                                                                 |

---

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

---

## Features

**Networking**

- NAT or host-only [switches](docs/guides/networking.md#switches)
  with [DHCP reservations](docs/guides/networking.md#dhcp-reservations), a DNS proxy, IPv6
  and [port forwarding](docs/guides/networking.md#port-forwarding).
- [Cables](docs/guides/networking.md#links) between two VMs that carry every frame unchanged, with any MTU from 1280 to
  65535.
- [Plug and unplug](docs/guides/networking.md#change-the-wiring-at-runtime) cables and single NICs while the lab runs.

**Disks and images**

- [Pull](docs/guides/images.md#pull-an-image) an official cloud image once; every node boots from a private
  copy-on-write [overlay](docs/guides/storage.md#overlays), 10 GiB by default, that costs only the blocks it writes.
- [`vz node reset`](docs/guides/managing-labs.md#reset-and-destroy) puts a node back to a clean disk.
- [VirtioFS shared folders](docs/guides/storage.md#shared-folders-virtiofs), NVMe,
  and [USB disks](docs/guides/storage.md#usb-disks-at-runtime) you can eject and insert.
- [Install from an ISO](docs/guides/storage.md#isos-and-installers) in a graphics window.

**First boot**

- Point [`init:`](docs/guides/cloud-init.md) at a `user-data` file or a seed folder and vz builds the cloud-init NoCloud
  seed disk for you.

**Access**

- [`vz node console`](docs/guides/consoles-and-displays.md#serial-console) attaches a Terminal window to a serial
  console. Recent output is replayed, so the login prompt is already there. Close the window to detach.
- [`vz node display`](docs/guides/consoles-and-displays.md#displays) shows the screen in a window, with keyboard and
  mouse.
- Saved [console logs](docs/guides/consoles-and-displays.md#console-logs), a
  shared [clipboard](docs/guides/consoles-and-displays.md#clipboard)
  and [sound](docs/guides/consoles-and-displays.md#sound).

<table>
  <tr>
    <td><img src="examples/32-macos/screenshot.jpg" alt="vz node display of a macOS 27 guest: System Settings shows About with macOS Golden Gate 27.2.1, an Apple M3 Pro (Virtual) chip, 8 GB of memory and an Apple Virtual Display at 1920 by 1080" width="420"><br><a href="examples/32-macos/">macOS 27</a> (<code>platform: apple</code>)</td>
    <td><img src="examples/33-ubuntu-desktop/screenshot.jpg" alt="vz node display of Ubuntu 26.04.1 LTS with GNOME, showing the Welcome to Ubuntu screen" width="420"><br><a href="examples/33-ubuntu-desktop/">Ubuntu 26.04 GNOME</a></td>
  </tr>
  <tr>
    <td><img src="examples/34-fedora-desktop/screenshot.jpg" alt="vz node display of Fedora 44 with GNOME 50 in the activities overview" width="420"><br><a href="examples/34-fedora-desktop/">Fedora 44 GNOME</a></td>
    <td><img src="examples/09-linux-desktop/screenshot.jpg" alt="vz node display of a Debian 13 Xfce desktop with a terminal showing the Debian version, the arm64 kernel and the memory" width="420"><br><a href="examples/09-linux-desktop/">Debian 13 Xfce</a></td>
  </tr>
</table>

**Hardware you can toggle**

- A [memory balloon](docs/guides/managing-labs.md#memory-balloon), [Rosetta](docs/guides/storage.md#rosetta), [nested virtualization](docs/guides/managing-labs.md#nested-virtualization)
  (M3 and newer) and [Secure Boot](docs/guides/managing-labs.md#secure-boot).
- [macOS guests](docs/guides/images.md#macos-guests) on Apple's Mac machine (`platform: apple`).

**Automation**

- Every command speaks [`--json`](docs/guides/automation.md#json-output),
  and [exit codes](docs/guides/automation.md#exit-codes) are reliable.
- Works well with [Ansible](examples/28-ansible-control/), [Terraform](examples/25-dns-server/)
  and [kubectl](examples/29-k3s-cluster/): each has a [ready-made example](docs/guides/automation.md#examples-with-tools).
- Lab files are checked against a [JSON Schema](docs/reference/schema.md) and dozens
  of [semantic rules](docs/reference/validation.md) before anything starts.

---

## Images

<div align="center">
<img src="docs/assets/vz-image-ls.svg" alt="vz image ls lists cloud disks for Debian, Ubuntu, Fedora, AlmaLinux, Rocky Linux, CentOS Stream, openSUSE, Alpine, OpenWrt and Talos, a Fedora Workstation disk, installer ISOs for nine systems and the macOS restore image, each with the site it is downloaded from" width="866">
</div>

`vz image pull` downloads from each distribution's own servers, not from a vz mirror:

<div align="center">
<img src="docs/assets/vz-image-pull.svg" alt="vz image pull debian-13 downloads from cloud.debian.org, verifies the SHA512 against Debian's SHA512SUMS, unpacks it to a raw disk and prints the line to paste into lab.yaml" width="866">
</div>

Any other arm64 UEFI disk or
[installer ISO](docs/guides/storage.md#isos-and-installers) boots too: list it under `disks`.

---

## How vz compares

|                                                                                 | [vz](docs/README.md) | [Lima](https://lima-vm.io) | [Vagrant](https://www.vagrantup.com) | [VMware](https://www.vmware.com/products/desktop-hypervisor/workstation-and-fusion) | [Parallels](https://www.parallels.com) | [VirtualBox](https://www.virtualbox.org) | [UTM](https://mac.getutm.app) | [QEMU](https://www.qemu.org) | [Tart](https://tart.run) | [Multipass](https://canonical.com/multipass) | [containerlab](https://containerlab.dev) |
|---------------------------------------------------------------------------------|:--------------------:|:--------------------------:|:------------------------------------:|:-----------------------------------------------------------------------------------:|:--------------------------------------:|:----------------------------------------:|:-----------------------------:|:----------------------------:|:------------------------:|:--------------------------------------------:|:----------------------------------------:|
| [networking from a file](docs/guides/networking.md)                      |          ✅          |             ➖             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [VM-to-VM links](docs/guides/networking.md#links)                        |          ✅          |             ❌             |                  ❌                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ✅              |            ❌            |                      ❌                      |                    ✅                    |
| [No root, kernel driver or system daemon](docs/getting-started/installation.md) |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ➖                    |              ✅               |              ➖              |            ✅            |                      ❌                      |                    ❌                    |
| [VMs from a file](docs/reference/lab-file.md#nodes)                      |          ✅          |             ✅             |                  ✅                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [storage from a file](docs/guides/storage.md)                            |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ❌                      |                    ✅                    |
| [cloud-init](docs/guides/cloud-init.md)                                |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ❌               |              ❌              |            ❌            |                      ✅                      |                    ❌                    |
| [Apple Virtualization framework](docs/architecture/overview.md)                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ➖                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| [serial console](docs/guides/consoles-and-displays.md#serial-console)           |          ✅          |             ➖             |                  ➖                  |                                         ➖                                          |                   ➖                   |                    ➖                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ➖                    |
| [graphical console](docs/guides/consoles-and-displays.md#displays)              |          ✅          |             ➖             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [ISO installer](docs/guides/storage.md#isos-and-installers)               |          ✅          |             ➖             |                  ❌                  |                                         ✅                                          |                   ✅                   |                    ✅                    |              ✅               |              ✅              |            ✅            |                      ❌                      |                    ❌                    |
| [json output](docs/guides/automation.md)                                 |          ✅          |             ✅             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ❌               |              ➖              |            ✅            |                      ✅                      |                    ✅                    |
| [macOS guests](docs/guides/images.md#macos-guests)                              |          ✅          |             ➖             |                  ➖                  |                                         ❌                                          |                   ✅                   |                    ❌                    |              ✅               |              ❌              |            ✅            |                      ❌                      |                    ❌                    |
| Windows guests                                                                  |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ➖                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| x86 guests (emulated)                                                           |          ❌          |             ✅             |                  ➖                  |                                         ❌                                          |                   ❌                   |                    ❌                    |              ✅               |              ✅              |            ❌            |                      ❌                      |                    ❌                    |
| 3D graphics                                                                     |          ❌          |             ❌             |                  ➖                  |                                         ✅                                          |                   ✅                   |                    ❌                    |              ➖               |              ➖              |            ❌            |                      ❌                      |                    ❌                    |
| [License](LICENSE)                                                              |      Apache 2.0      |         Apache 2.0         |               BUSL 1.1               |                                     Proprietary                                     |              Proprietary               |                 GPL 3.0                  |          Apache 2.0           |           GPL 2.0            |       Fair Source        |                   GPL 3.0                    |               BSD 3-Clause               |
| Free                                                                            |          ✅          |             ✅             |                  ✅                  |                                         ✅                                          |                   ❌                   |                    ✅                    |              ✅               |              ✅              |            ➖            |                      ✅                      |                    ✅                    |

When to pick another tool, and what vz does not do: [How vz compares](docs/getting-started/comparison.md).

## Requirements

| Requirement | Details                                                                                     |
|-------------|---------------------------------------------------------------------------------------------|
| Mac         | Apple silicon (M1 or newer) with macOS 27 or newer. Nested virtualization needs M3 or newer |
| Guests      | arm64 systems that boot with UEFI                                                           |
| Optional    | `qemu-img` (`brew install qemu`) converts qcow2 images faster                               |

## Install

<details open>
<summary><b>Release tarball</b></summary>

The [latest release](https://github.com/rayanparsa/vz/releases/latest) has an arm64 build,
ad-hoc signed with the virtualization entitlement, and a `checksums.txt` with its SHA-256. These
links always point at the newest release:

```bash
curl -fsSL https://github.com/rayanparsa/vz/releases/latest/download/vz-darwin-arm64.tar.gz | sudo tar -xz -C /usr/local
vz --version
```

Run it again to upgrade. See [Installation](docs/getting-started/installation.md).
</details>

<details>
<summary><b>From source</b></summary>

```bash
git clone https://github.com/rayanparsa/vz.git
cd vz
make release                 # builds and signs .build/release/vz
sudo make install            # copies to /usr/local/bin and /usr/local/share/vz
```

</details>

See [Installation](docs/getting-started/installation.md) for details and for checking your setup.

## [Quick start guide](docs/getting-started/quick-start.md)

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

`vz <command> --help` for any command.


<b>The command menu</b>
<br>
<img src="docs/assets/vz-help.svg" alt="vz on its own shows the commands grouped as lab, runtime and tool, the options every lab command takes, and four commands to get started" width="760">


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

[`examples/`](examples/README.md) holds 35 ready-to-run labs.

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

