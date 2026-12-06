# 09 Linux desktop

A Debian Xfce desktop in a window, with sound and a shared clipboard.

<img src="../../docs/assets/debian-desktop.jpg" alt="vz node display of a Debian 13 Xfce desktop with a terminal showing the Debian version, the arm64 kernel and the memory" width="800">

## What you practice

- `displays`, `sound` and `clipboard`
- Why a desktop needs the full kernel (`debian-13-generic` has the virtio_gpu driver)

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.109.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_desktop["desktop<br/>Xfce desktop"]
    sw_mgmt ---|"mgmt 10.109.0.11"| n_desktop
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `desktop` | `debian-13-generic` | 4 / 4GiB | mgmt 10.109.0.11 | Xfce desktop |

## Before you start

```bash
vz image pull disk debian-13-generic
```

## Run it

```bash
cd examples/09-linux-desktop
vz validate
vz up
vz node ls
ssh lab@10.109.0.11        # password: lab
```

The desktop is about 1 GB of packages: the first boot takes several minutes. Watch it with `vz node logs desktop --follow`.

## Try it

```bash
vz node display desktop     # log in as lab / lab
```

Copy text on the Mac and paste it into the Xfce terminal. Play a sound in Firefox.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
