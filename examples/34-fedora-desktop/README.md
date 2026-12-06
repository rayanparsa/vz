# 34 Fedora desktop

A Fedora 44 GNOME desktop in a window, installed on the cloud image at first boot.

<img src="../../docs/assets/fedora-desktop.jpg" alt="vz node display of Fedora 44 with GNOME 50 in the activities overview" width="800">

## What you practice

- A desktop on a cloud image: cloud-init installs the `@gnome-desktop` group on the first boot
- `displays` and `sound`
- GNOME without GPU acceleration: Virtualization's virtio graphics are 2D, so the desktop renders in software

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.134.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_desktop["desktop<br/>GNOME desktop (Fedora)"]
    sw_mgmt ---|"mgmt 10.134.0.11"| n_desktop
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `desktop` | `fedora-44` | 4 / 6GiB | mgmt 10.134.0.11 | GNOME desktop (Fedora) |

## Before you start

```bash
vz image pull disk fedora-44
```

## Run it

```bash
cd examples/34-fedora-desktop
vz validate
vz up
vz node ls
ssh lab@10.134.0.11        # password: lab
```

The desktop is about 1.5 GB of packages: the first boot takes 5 to 10 minutes. Watch it with `vz node logs desktop --follow`, or wait for `cloud-init status` to say `done` over SSH.

## Try it

```bash
vz node display desktop     # log in as lab / lab
```

GNOME opens the activities overview after you log in. Guest audio plays on the Mac's default output (`sound: { output: true }`).

## Notes

- The clipboard is not shared: `spice-vdagent` cannot reach the clipboard in GNOME's Wayland session. [09 Linux desktop](../09-linux-desktop/) (Xfce on X11) shares it.
- Use one display. Virtualization gives each display its own graphics device, and GNOME uses only the first.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
