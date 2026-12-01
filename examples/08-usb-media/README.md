# 08 USB media

A USB stick you plug and unplug while the VM runs, like a real removable disk.

## What you practice

- USB disks with `connected: false`
- `vz media insert` and `vz media eject` on a running VM

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.108.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_box["box<br/>Gets a USB stick on demand"]
    sw_mgmt ---|"mgmt 10.108.0.11"| n_box
    d_box_1[("usb-stick.asif<br/>usb 1GiB, not inserted")]
    n_box --- d_box_1
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `box` | `debian-13` | 1 / 1GiB | mgmt 10.108.0.11 | Gets a USB stick on demand |

## Before you start

```bash
vz image pull disk debian-13
```

## Run it

```bash
cd examples/08-usb-media
vz validate
vz up
vz node ls
ssh lab@10.108.0.11        # password: lab
```

## Try it

```bash
ssh lab@10.108.0.11 'lsblk'              # no sda yet
vz media insert box/1                # disk 1 in lab.yaml
ssh lab@10.108.0.11 'sudo dmesg | tail -5; lsblk'
ssh lab@10.108.0.11 'sudo mkfs.ext4 -q -L stick /dev/sda && sudo mount /dev/sda /mnt && echo saved | sudo tee /mnt/note && sudo umount /mnt'
vz media eject box/1
vz media insert box/1                # the file is still on the stick
ssh lab@10.108.0.11 'sudo mount /dev/sda /mnt && cat /mnt/note'
```

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
