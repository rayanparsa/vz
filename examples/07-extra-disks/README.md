# 07 Extra disks

A VM with a bigger root disk, a virtio data disk and an NVMe disk, formatted and mounted by cloud-init.

## What you practice

- Disk buses: `virtio` (`/dev/vdX`) and `nvme` (`/dev/nvmeXn1`)
- `size` on an overlay (a bigger root disk) and on a new `.asif` file
- cloud-init `fs_setup` and `mounts`

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.107.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_store["store<br/>Root 32GiB, /data 8GiB, /fast 4GiB"]
    sw_mgmt ---|"mgmt 10.107.0.11"| n_store
    d_store_1[("data.asif<br/>virtio 8GiB")]
    n_store --- d_store_1
    d_store_2[("fast.asif<br/>nvme 4GiB")]
    n_store --- d_store_2
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `store` | `debian-13` | 1 / 1GiB | mgmt 10.107.0.11 | Root 32GiB, /data 8GiB, /fast 4GiB |

## Before you start

```bash
vz image pull disk debian-13
```

## Run it

```bash
cd examples/07-extra-disks
vz validate
vz up
vz node ls
ssh lab@10.107.0.11        # password: lab
```

## Try it

```bash
ssh lab@10.107.0.11 'lsblk; df -h / /data /fast'
ssh lab@10.107.0.11 'sudo dd if=/dev/zero of=/fast/test bs=1M count=512 oflag=direct status=progress'
ls -lh data.asif fast.asif     # ASIF files only grow as the guest writes
```

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
