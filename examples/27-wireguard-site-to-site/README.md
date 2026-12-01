# 27 WireGuard site to site

Two sites joined by an encrypted WireGuard tunnel across a shared network, routing each other's LANs.

## What you practice

- A WireGuard tunnel with `wg-quick`: keys, `AllowedIPs` and endpoints
- Routing whole LANs through a tunnel
- Seeing that only encrypted UDP crosses the shared network

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.127.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_gwa["gwa<br/>Site A gateway, wg0 10.99.0.1"]
    sw_mgmt -.-|"mgmt 10.127.0.11"| n_gwa
    n_gwb["gwb<br/>Site B gateway, wg0 10.99.0.2"]
    sw_mgmt -.-|"mgmt 10.127.0.12"| n_gwb
    n_ha["ha<br/>Host at site A"]
    sw_mgmt -.-|"mgmt 10.127.0.13"| n_ha
    n_hb["hb<br/>Host at site B"]
    sw_mgmt -.-|"mgmt 10.127.0.14"| n_hb
    n_gwa ===|"link site-a<br/>gwa lan: 192.168.1.1/24<br/>ha lan: 192.168.1.10/24"| n_ha
    n_gwb ===|"link site-b<br/>gwb lan: 192.168.2.1/24<br/>hb lan: 192.168.2.10/24"| n_hb
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `gwa` | `debian-13` | 1 / 1GiB | mgmt 10.127.0.11; lan 192.168.1.1/24 | Site A gateway, wg0 10.99.0.1 |
| `gwb` | `debian-13` | 1 / 1GiB | mgmt 10.127.0.12; lan 192.168.2.1/24 | Site B gateway, wg0 10.99.0.2 |
| `ha` | `debian-13` | 1 / 1GiB | mgmt 10.127.0.13; lan 192.168.1.10/24 | Host at site A |
| `hb` | `debian-13` | 1 / 1GiB | mgmt 10.127.0.14; lan 192.168.2.10/24 | Host at site B |

## Before you start

```bash
vz image pull disk debian-13
```

## Run it

```bash
cd examples/27-wireguard-site-to-site
vz validate
vz up
vz node ls
ssh lab@10.127.0.11        # password: lab
```

First boot installs packages; give it a minute or two after `vz up` returns.

## Try it

```bash
ssh lab@10.127.0.11 'sudo wg show'
ssh lab@10.127.0.13 'traceroute -n 192.168.2.10'           # ha -> gwa -> (tunnel) -> gwb -> hb
ssh lab@10.127.0.11 'sudo tcpdump -ni mgmt -c 6 udp port 51820' &
ssh lab@10.127.0.13 'ping -c 3 192.168.2.10'               # tcpdump shows only UDP 51820
vz port down gwb/mgmt                                  # the tunnel's path is gone
vz port up gwb/mgmt                                    # traffic resumes within seconds
```

## Notes

The keys in `init/gwa` and `init/gwb` were generated for this example and are public now.
Use them only in this lab: `wg genkey | tee private | wg pubkey > public` makes new ones.
The `mgmt` switch stands in for the internet between the two sites.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
