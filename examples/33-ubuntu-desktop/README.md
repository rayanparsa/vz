# 33 Ubuntu desktop

An Ubuntu 26.04 GNOME desktop in a window, installed on the cloud image at first boot.

<img src="../../docs/assets/ubuntu-desktop.jpg" alt="vz node display of Ubuntu 26.04.1 LTS with GNOME, showing the Welcome to Ubuntu screen" width="800">

## What you practice

- A desktop on a cloud image: cloud-init installs `ubuntu-desktop-minimal` on the first boot
- `displays` and `sound`
- GNOME without GPU acceleration: Virtualization's virtio graphics are 2D, so the desktop renders in software

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.133.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_desktop["desktop<br/>GNOME desktop (Ubuntu)"]
    sw_mgmt ---|"mgmt 10.133.0.11"| n_desktop
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `desktop` | `ubuntu-26.04` | 4 / 6GiB | mgmt 10.133.0.11 | GNOME desktop (Ubuntu) |

## Before you start

```bash
vz image pull disk ubuntu-26.04
```

## Run it

```bash
cd examples/33-ubuntu-desktop
vz validate
vz up
vz node ls
ssh lab@10.133.0.11        # password: lab
```

The desktop is about 1.5 GB of packages: the first boot takes 5 to 10 minutes. Watch it with `vz node logs desktop --follow`, or wait for `cloud-init status` to say `done` over SSH.

## Try it

```bash
vz node display desktop     # log in as lab / lab
```

Ubuntu shows its welcome screen on the first login. Guest audio plays on the Mac's default output (`sound: { output: true }`).

## Notes

- The clipboard is not shared: `spice-vdagent` cannot reach the clipboard in GNOME's Wayland session. [09 Linux desktop](../09-linux-desktop/) (Xfce on X11) shares it.
- Use one display. Virtualization gives each display its own graphics device, and GNOME uses only the first.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
