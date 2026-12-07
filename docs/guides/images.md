# OS images

vz boots nodes from disk images on your Mac. `vz image pull` downloads the official
arm64 cloud disks and installer ISOs that distributions publish, checks them against the
distribution's own checksum list, and writes a file a lab can boot. It can also download the
macOS restore image for `platform: apple` nodes. You can also bring your own disk or ISO.

Each catalog image has its own image maker: the code that knows how that OS publishes its
image and how to turn the download into a file a node lists under `disks`. Image makers only
prepare files. The machine a node boots on comes from its `platform`, never from the image.

## List what you can pull

```bash
vz image ls          # everything
vz image ls disk     # cloud disks only
vz image ls iso      # installer ISOs only
vz image ls ipsw     # macOS restore images only
```

The table shows each image's name, type, aliases, release, notes, support level and whether
it is already pulled. The last line prints the images directory.

## Pull an image

```bash
vz image pull debian-13          # the cloud disk (same as: vz image pull disk debian-13)
vz image pull iso debian-13      # the installer ISO
vz image pull ipsw macos         # the newest macOS this Mac can run (about 26 GB)
```

Without a type, `pull` fetches the cloud disk. Names are not case sensitive, and an alias works
anywhere a name does:

```bash
vz image pull ubuntu             # ubuntu-26.04
vz image pull iso debian         # iso/debian-13
```

When the pull finishes, vz prints the disk line to paste into a node:

```yaml
disks: [{ path: ~/.vz/images/debian-13-genericcloud-arm64.raw, overlay: true }]
```

### Options

| Option | What it does |
|---|---|
| `-o`, `--output <dir>` | Write to another images directory. Default: `~/.vz/images`. Relative paths start at the current folder; `~` works. |
| `--force` | Pull again even if the file is already there. |
| `--json` | Machine-readable output (see [Automation](automation.md)). |

`vz image ls -o <dir>` shows what is pulled in that directory.

> [!NOTE]
> `~/.vz` moves when `VZ_HOME` is set to an absolute path. See
> [Files and environment](../reference/files-and-environment.md).

## What a pull does

```mermaid
flowchart LR
    list["Checksum list<br/>(published by the distribution)"] --> resolve["Find the file<br/>and its digest"]
    resolve --> cached{"Verified copy in<br/>~/.vz/cache?"}
    cached -- yes --> unpack
    cached -- no --> download["Download to<br/>*.partial"] --> verify["Check SHA-256<br/>or SHA-512"] --> unpack
    unpack["Unpack<br/>(tar.xz, qcow2, xz, gzip, or as is)"] --> final["~/.vz/images/<file>"]
```

1. **Checksum list.** vz reads the list the distribution publishes next to the image
   (`SHA512SUMS`, `SHA256SUMS`, `CHECKSUM` and so on).
2. **Cache.** If `~/.vz/cache` already holds the download and it still matches the list,
   it is reused. Otherwise the file is downloaded to a `.partial` file and checked.
   A file that does not match is deleted and the pull fails.
3. **Unpack.** The verified download becomes the file a lab uses:

   | Source format | Result | How |
   |---|---|---|
   | `tar.xz` with a raw disk inside (Debian, Kali) | sparse `.raw` | `/usr/bin/tar` streams the member out |
   | `qcow2` (Ubuntu, Fedora, AlmaLinux, Rocky, CentOS, openSUSE, Alpine) | sparse `.raw` | `qemu-img convert` when it is installed, otherwise vz's built-in converter |
   | `.raw.xz` (Fedora Workstation, Talos) | sparse `.raw` | the Compression framework's xz decoder |
   | `.img.gz` (OpenWrt) | sparse `.raw` | `/usr/bin/gzip` |
   | `.iso` | `.iso` | copied as is (an APFS clone, no second copy of the bytes) |

4. **Write.** The result is written next to its final name and renamed into place, so an
   interrupted pull never leaves a half-written image behind.

The cache only saves downloads. It is safe to delete `~/.vz/cache` at any time.

<details>
<summary>About the built-in qcow2 converter</summary>

Virtualization.framework cannot open qcow2, so qcow2 disks are converted to raw. vz uses
`qemu-img` from your `PATH`, or from `/opt/homebrew/bin` or `/usr/local/bin`. Install it with
`brew install qemu` for faster conversion.

Without `qemu-img`, vz converts the file itself. The built-in converter reads qcow2
versions 2 and 3, zero clusters and zlib-compressed clusters. It refuses, with a clear error,
images with a backing file, encryption, an external data file, extended L2 entries or zstd
compression. Snapshots are ignored: the active image is converted.

</details>

## Shipped images

| Name | Type | Aliases | Release | Notes | Support | File written |
|---|---|---|---|---|---|---|
| `debian-13` | disk | `debian` | Debian 13 trixie cloud | cloud kernel, no displays | tested | `debian-13-genericcloud-arm64.raw` |
| `debian-13-generic` | disk |  | Debian 13 trixie generic | full kernel, displays work | tested | `debian-13-generic-arm64.raw` |
| `debian-12` | disk |  | Debian 12 bookworm cloud | cloud kernel, no displays | tested | `debian-12-genericcloud-arm64.raw` |
| `ubuntu-24.04` | disk |  | Ubuntu 24.04 LTS noble | qcow2, converted to raw | tested | `ubuntu-24.04-server-cloudimg-arm64.raw` |
| `ubuntu-26.04` | disk | `ubuntu` | Ubuntu 26.04 LTS resolute | qcow2, converted to raw | tested | `ubuntu-26.04-server-cloudimg-arm64.raw` |
| `fedora-44` | disk | `fedora` | Fedora 44 Cloud | qcow2, converted to raw | tested | `fedora-44-cloud-arm64.raw` |
| `almalinux-10` | disk | `almalinux` | AlmaLinux 10 GenericCloud | RHEL family; qcow2, converted | tested | `almalinux-10-cloud-arm64.raw` |
| `rocky-10` | disk | `rocky` | Rocky Linux 10 GenericCloud | RHEL family; qcow2, converted | tested | `rocky-10-cloud-arm64.raw` |
| `centos-stream-10` | disk | `centos` | CentOS Stream 10 GenericCloud | RHEL upstream; qcow2, converted | tested | `centos-stream-10-cloud-arm64.raw` |
| `opensuse-tumbleweed` | disk | `opensuse`, `tumbleweed` | openSUSE Tumbleweed Minimal-VM | rolling; qcow2, converted | tested | `opensuse-tumbleweed-cloud-arm64.raw` |
| `alpine-3.25` | disk | `alpine` | Alpine Linux 3.25 cloud | tiny; log in over SSH, no console prompt | tested | `alpine-3.25-cloud-arm64.raw` |
| `openwrt-25.12` | disk | `openwrt` | OpenWrt 25.12 armsr | router OS; no cloud-init, uci on the console | tested | `openwrt-25.12-armsr-arm64.raw` |
| `fedora-44-workstation` | disk |  | Fedora 44 Workstation | GNOME preinstalled; set up on the display | tested | `fedora-44-workstation-arm64.raw` |
| `talos-1.14.7` | disk | `talos` | Talos Linux 1.14.7 | nocloud; init is a machine config | tested | `talos-1.14.7-nocloud-arm64.raw` |
| `debian-13` | iso | `debian` | Debian 13 trixie netinst | installer; use node display | tested | `debian-13-netinst-arm64.iso` |
| `ubuntu-26.04-desktop` | iso | `ubuntu-desktop` | Ubuntu 26.04 LTS Desktop | GNOME installer; use node display | tested | `ubuntu-26.04-desktop-arm64.iso` |
| `ubuntu-26.04-server` | iso | `ubuntu` | Ubuntu 26.04 LTS Server | installer; use node display | tested | `ubuntu-26.04-server-arm64.iso` |
| `fedora-44-workstation` | iso | `fedora-workstation` | Fedora 44 Workstation Live | installer; use node display | tested | `fedora-44-workstation-arm64.iso` |
| `fedora-44` | iso | `fedora` | Fedora 44 netinst | installer; use node display | tested | `fedora-44-arm64.iso` |
| `rocky-10` | iso | `rocky` | Rocky Linux 10 minimal | installer; use node display | tested | `rocky-10-minimal-arm64.iso` |
| `almalinux-10` | iso | `almalinux` | AlmaLinux 10 minimal | installer; use node display | tested | `almalinux-10-minimal-arm64.iso` |
| `alpine-3.25` | iso | `alpine` | Alpine Linux 3.25 virt | installer; setup-alpine on the console | tested | `alpine-3.25-virt-arm64.iso` |
| `kali` | iso |  | Kali Linux netinst | installer; use node display | tested | `kali-netinst-arm64.iso` |
| `macos` | ipsw |  | macOS, the newest this Mac supports | installs on the first start | tested | `macos-arm64.ipsw` |

"Tested" means the image boots to a login prompt (or its own ready signal) under vz.
`vz image ls` is always the current list for your build.

### Talos

`talos-1.14.7` (alias `talos`) is a Talos Linux nocloud disk from the [image factory](https://factory.talos.dev/).
The factory does not publish a checksum list for this file, so vz checks the download against the
sha256 pinned in the image maker. The image is built with `console=tty1` and `console=hvc0`, so the
screen and `vz node console` both show the console.

It reads the same `cidata` seed as cloud-init, and `user-data` must be a Talos machine config
(`version: v1alpha1`). A `#cloud-config` seed leaves the node in maintenance mode. There is no SSH
login: use `talosctl`. The first control plane node needs `talosctl bootstrap` once before etcd
starts. See [example 35](../../examples/35-talos/).

> [!TIP]
> Pick `debian-13-generic` when you need a display, a desktop or VirtioFS shares. The
> `debian-13` cloud kernel is smaller but has no `virtio_gpu` driver, and the
> [shared folders example](../../examples/06-shared-folders/) uses the generic kernel for its
> virtiofs driver.

The Debian, Ubuntu and Kali ISOs always download the newest point release in the checksum list,
but the local file name has no point release in it, so lab files keep working after an update.

### A desktop without waiting

The cloud disks have no desktop: examples [33](../../examples/33-ubuntu-desktop/) and
[34](../../examples/34-fedora-desktop/) install GNOME with cloud-init on the first boot, which takes
5 to 10 minutes. For a desktop right away, use `fedora-44-workstation`: GNOME is preinstalled, and
GNOME's own first-run setup creates the user on the display, since this image has no cloud-init.

<img src="../assets/fedora-workstation.jpg" alt="vz node display of the fedora-44-workstation disk on its first boot: GNOME Initial Setup asks for the full name and user name" width="800">

```yaml
nodes:
  - name: ws
    cpus: 4
    memory: 6GiB
    displays: [{ width: 1920, height: 1080 }]
    disks: [{ path: ~/.vz/images/fedora-44-workstation-arm64.raw, overlay: true, size: 32GiB }]
```

To install a desktop the way you would on a PC, use an installer ISO such as
`ubuntu-26.04-desktop` or `fedora-44-workstation` with an empty disk, as in
[Use a pulled file](#use-a-pulled-file). Give the node 4 GiB of memory or more and a 20 GiB disk.

<img src="../assets/fedora-workstation-live.jpg" alt="vz node display of the Fedora 44 Workstation Live ISO: GNOME offers Install Fedora Linux or Not Now" width="800">

### OpenWrt

`openwrt-25.12` is the OpenWrt router OS for Arm SystemReady machines (UEFI and virtio). It ignores
`init`: configure it on its console (`vz node console`) with `uci`. Its first NIC takes a DHCP
address.

## Use a pulled file

A node does not name a catalog image. It lists the file the pull wrote, under `disks`.
Every node on the default `generic` platform boots its disks on the same machine: generic Arm
platform, UEFI, a virtio serial console on `hvc0`, the lab file's displays, and the cloud-init
seed from `init:`. Which distribution the disk came from does not change the machine.

```yaml
nodes:
  - name: vm1
    disks:
      - { path: ~/.vz/images/debian-13-genericcloud-arm64.raw, overlay: true }

  - name: installer
    disks:
      - { bus: usb, path: ~/.vz/images/debian-13-netinst-arm64.iso, readOnly: true }
      - { bus: virtio, path: disks/root.asif, size: 20GiB }
```

Put an installer ISO on the USB bus so you can eject it with `vz media eject` after the
install. The second disk is the empty disk the installer writes to.

## macOS guests

macOS runs on Apple's Mac machine, so its node says `platform: apple`. Apple publishes no ready
macOS disk, only a restore image (IPSW). It works like an installer ISO: list it under `disks`,
next to an empty disk, and the first `vz up` installs macOS onto that disk.

<img src="../../examples/32-macos/screenshot.jpg" alt="vz node display of a macOS 27 guest: System Settings shows About with macOS Golden Gate 27.2.1, an Apple M3 Pro (Virtual) chip, 8 GB of memory and an Apple Virtual Display at 1920 by 1080" width="800">

```bash
vz image pull ipsw macos         # about 26 GB; checks the free space first
```

```yaml
nodes:
  - name: mac
    platform: apple
    cpus: 4
    memory: 8GiB
    init: ./init/mac/user-data
    disks:
      - { path: ~/.vz/images/macos-arm64.ipsw }   # installer media: read, never attached
      - { path: macos.asif, size: 80GiB }             # macOS installs here
    interfaces:
      - { name: en0, attach: switch/lan }
```

`init/mac/user-data` is the same `#cloud-config` format a Linux node uses. vz reads it on
the Mac and turns it into the account macOS creates on its first boot, without Setup Assistant
(macOS 27 guests):

```yaml
#cloud-config
users:
  - { name: lab, gecos: Lab User, plain_text_passwd: labpass }
ssh_pwauth: true               # Remote Login (SSH); on unless false
```

Then:

```bash
vz up                      # returns once the install has started
vz node ls                 # "installing N%" for a few minutes (about 4 on an M3 Pro), then "running"
vz node display mac        # the macOS screen
ssh lab@<address from node ls>
```

- There is no serial console: use `vz node display` or SSH.
- Without `init`, macOS runs Setup Assistant on the display.
- Only the first user, its password (at least 4 characters), its full name (`gecos`) and `ssh_pwauth` are used.
  `vz validate` warns about anything else in the file.
- Once macOS is installed, the node starts without the `.ipsw`; you may remove it.
- `vz node reset` deletes the installed system's Mac files, so the next `up` installs again.
- One Mac runs at most 2 macOS nodes at a time.

See [platform in the lab file reference](../reference/lab-file.md#platform) for every rule.

## Your own disk or ISO

Nothing has to be pulled. Point `disks` at a file of your own. The node is still the generic
UEFI machine with the serial console, since `platform` defaults to `generic`.

```yaml
nodes:
  - name: mine
    cpus: 2
    memory: 2GiB
    disks:
      - { path: ./disks/my-appliance.raw, overlay: true }
    init: ./init/mine
    interfaces:
      - { name: eth0, attach: switch/lan }
```

The disk format comes from the file extension: `.asif`, `.raw`, `.img` or `.iso`. The guest
must boot arm64 UEFI. To use a qcow2 disk of your own, convert it to raw first:

```bash
qemu-img convert -p -f qcow2 -O raw my-disk.qcow2 my-disk.raw
```

[Example 31](../../examples/31-hello-os/) boots a disk you build yourself: a tiny
operating system in Rust that prints `hi` on the console.

See [Storage](storage.md) for buses, overlays and installer disks.

## Update or replace a pulled disk

```bash
vz image pull debian-13 --force
```

If the distribution published a new build, this downloads it and replaces the file in
`~/.vz/images`.

> [!WARNING]
> Nodes with `overlay: true` keep their changes as blocks on top of the base file. After the
> base changes, their old overlays no longer match it. Reset those nodes so they start from the
> new base:
>
> ```bash
> vz down
> vz node reset vm1 vm2 --yes
> vz up
> ```

## See also

- [Storage](storage.md): disks, overlays and installer ISOs
- [cloud-init](cloud-init.md): first-boot setup for cloud disks
- [CLI reference](../reference/cli.md)
- [Adding an OS image](../development/adding-an-os-image.md)
