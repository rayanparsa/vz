# 19 Link bonding

Two cables bonded into one interface. Unplug the active one and the bond keeps going.

## What you practice

- Bonds in netplan (`active-backup`, MII monitoring)
- Failover when a cable is unplugged

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.119.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_a["a<br/>Bond end A"]
    sw_mgmt -.-|"mgmt 10.119.0.11"| n_a
    n_b["b<br/>Bond end B"]
    sw_mgmt -.-|"mgmt 10.119.0.12"| n_b
    n_a ===|"link l1<br/>no IP addresses"| n_b
    n_a ===|"link l2<br/>no IP addresses"| n_b
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `a` | `debian-13` | 1 / 1GiB | mgmt 10.119.0.11 | Bond end A |
| `b` | `debian-13` | 1 / 1GiB | mgmt 10.119.0.12 | Bond end B |

## Before you start

```bash
vz image pull disk debian-13
```

## Run it

```bash
cd examples/19-bonding
vz validate
vz up
vz node ls
ssh lab@10.119.0.11        # password: lab
```

## Try it

```bash
ssh lab@10.119.0.11 'cat /proc/net/bonding/bond0'
ssh lab@10.119.0.11 'ping -D 172.16.19.2'      # leave running
vz link down l1                            # the bond moves to l2
ssh lab@10.119.0.11 'grep "Active Slave" /proc/net/bonding/bond0'
vz link up l1
```

## Notes

Every node also has a `mgmt` NIC on a NAT switch: out-of-band access from the Mac and package downloads. The exercise traffic stays on the links.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
