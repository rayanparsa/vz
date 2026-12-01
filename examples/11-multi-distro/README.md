# 11 Five distributions

Debian, Ubuntu, Fedora, AlmaLinux and Rocky Linux side by side on one switch.

## What you practice

- One cloud-init file that works on every distribution
- Comparing package managers, init and network stacks

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.111.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_debian["debian<br/>debian-13"]
    sw_mgmt ---|"mgmt DHCP"| n_debian
    n_ubuntu["ubuntu<br/>ubuntu-26.04"]
    sw_mgmt ---|"mgmt DHCP"| n_ubuntu
    n_fedora["fedora<br/>fedora-44"]
    sw_mgmt ---|"mgmt DHCP"| n_fedora
    n_alma["alma<br/>almalinux-10"]
    sw_mgmt ---|"mgmt DHCP"| n_alma
    n_rocky["rocky<br/>rocky-10"]
    sw_mgmt ---|"mgmt DHCP"| n_rocky
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `debian` | `debian-13` | 1 / 1GiB | mgmt DHCP | debian-13 |
| `ubuntu` | `ubuntu-26.04` | 1 / 1GiB | mgmt DHCP | ubuntu-26.04 |
| `fedora` | `fedora-44` | 1 / 1GiB | mgmt DHCP | fedora-44 |
| `alma` | `almalinux-10` | 1 / 1GiB | mgmt DHCP | almalinux-10 |
| `rocky` | `rocky-10` | 1 / 1GiB | mgmt DHCP | rocky-10 |

## Before you start

```bash
vz image pull disk debian-13
vz image pull disk ubuntu-26.04
vz image pull disk fedora-44
vz image pull disk almalinux-10
vz image pull disk rocky-10
```

## Run it

```bash
cd examples/11-multi-distro
vz validate
vz up
vz node ls                 # addresses come from DHCP
ssh lab@<address>             # password: lab
```

## Try it

```bash
for n in debian ubuntu fedora alma rocky; do vz node console $n; done
```

In each VM compare `cat /etc/os-release`, `uname -r`, the package manager
(`apt`, `dnf`), and the network stack (`networkctl` or `nmcli`).

## Notes

These nodes have no `network-config`, so each distribution configures DHCP its own way and
the addresses are not fixed: `vz node ls` shows them.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
