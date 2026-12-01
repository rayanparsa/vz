# 15 BGP between two networks

Two autonomous systems exchange their networks over eBGP, like two companies or an ISP and a customer.

## What you practice

- eBGP sessions and `network` statements in FRR
- `no bgp ebgp-requires-policy`, and what a route-map would replace it with
- Withdrawing a route and watching it disappear on the peer

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.115.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_h1["h1<br/>Host in AS 65001"]
    sw_mgmt -.-|"mgmt 10.115.0.11"| n_h1
    n_r1["r1<br/>AS 65001 border"]
    sw_mgmt -.-|"mgmt 10.115.0.12"| n_r1
    n_r2["r2<br/>AS 65002 border"]
    sw_mgmt -.-|"mgmt 10.115.0.13"| n_r2
    n_h2["h2<br/>Host in AS 65002"]
    sw_mgmt -.-|"mgmt 10.115.0.14"| n_h2
    n_h1 ===|"link h1-r1<br/>h1 lan: 192.168.11.10/24<br/>r1 lan: 192.168.11.1/24"| n_r1
    n_r1 ===|"link r1-r2<br/>r1 peer: 172.16.15.1/30<br/>r2 peer: 172.16.15.2/30"| n_r2
    n_r2 ===|"link r2-h2<br/>r2 lan: 192.168.12.1/24<br/>h2 lan: 192.168.12.10/24"| n_h2
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `h1` | `debian-13` | 1 / 1GiB | mgmt 10.115.0.11; lan 192.168.11.10/24 | Host in AS 65001 |
| `r1` | `debian-13` | 1 / 1GiB | mgmt 10.115.0.12; lan 192.168.11.1/24; peer 172.16.15.1/30 | AS 65001 border |
| `r2` | `debian-13` | 1 / 1GiB | mgmt 10.115.0.13; peer 172.16.15.2/30; lan 192.168.12.1/24 | AS 65002 border |
| `h2` | `debian-13` | 1 / 1GiB | mgmt 10.115.0.14; lan 192.168.12.10/24 | Host in AS 65002 |

## Before you start

```bash
vz image pull disk debian-13
```

## Run it

```bash
cd examples/15-bgp-two-as
vz validate
vz up
vz node ls
ssh lab@10.115.0.11        # password: lab
```

First boot installs packages; give it a minute or two after `vz up` returns.

## Try it

```bash
ssh lab@10.115.0.12 "sudo vtysh -c 'show bgp summary' -c 'show ip bgp'"
ssh lab@10.115.0.11 'ping -c 2 192.168.12.10'
ssh lab@10.115.0.13 "sudo vtysh -c 'conf t' -c 'router bgp 65002' -c 'address-family ipv4 unicast' -c 'no network 192.168.12.0/24'"
ssh lab@10.115.0.12 "sudo vtysh -c 'show ip bgp'"      # the route is gone
```

## Notes

Every node also has a `mgmt` NIC on a NAT switch: out-of-band access from the Mac and package downloads. The exercise traffic stays on the links.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
