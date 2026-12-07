# 35 Talos cluster

A two-node Talos Linux cluster: one control plane and one worker, reached with talosctl from the Mac.

## What you practice

- Pulling the Talos nocloud disk and booting it on the generic machine
- Passing a Talos machine config through the same NoCloud seed other labs use for cloud-init
- Reaching the nodes with talosctl and taking a kubeconfig for kubectl

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.135.0.0/24<br/>NAT to the internet"}}
    mac --- sw_mgmt
    n_cp["cp<br/>control plane"]
    sw_mgmt ---|"mgmt 10.135.0.11"| n_cp
    n_worker["worker<br/>worker"]
    sw_mgmt ---|"mgmt 10.135.0.12"| n_worker
```

| Node | Image | CPUs / memory | Addresses | Role |
|---|---|---|---|---|
| `cp` | `talos-1.14.7` | 2 / 3GiB | mgmt 10.135.0.11 | control plane |
| `worker` | `talos-1.14.7` | 2 / 2GiB | mgmt 10.135.0.12 | worker |

## Before you start

```bash
vz image pull disk talos
```

talosctl 1.14.7 matches this disk. A much newer client can refuse the release:

```bash
curl -fsSL -o talosctl https://github.com/siderolabs/talos/releases/download/v1.14.7/talosctl-darwin-arm64
chmod +x talosctl
```

## Run it

```bash
cd examples/35-talos
vz validate
vz up
vz node ls
```

The first boot pulls Kubernetes images. Give it a few minutes after `vz up` returns. etcd stays down until you bootstrap the control plane once:

```bash
./talosctl --talosconfig talosconfig bootstrap
./talosctl --talosconfig talosconfig health
```

There is no SSH login. `talosconfig` already points at 10.135.0.11. `bootstrap` is only for a new cluster.

## Try it

```bash
./talosctl --talosconfig talosconfig version          # client and server versions
./talosctl --talosconfig talosconfig -n 10.135.0.12 version
vz node console cp                                    # the Talos dashboard on hvc0
vz node display cp                                    # the same dashboard on the screen
./talosctl --talosconfig talosconfig kubeconfig kubeconfig
export KUBECONFIG=$PWD/kubeconfig
kubectl get nodes -o wide
```

kubectl: `brew install kubectl`. The kubeconfig's server is `https://10.135.0.11:6443`, which the Mac reaches on the NAT switch.

## Notes

`init/*/user-data` is a Talos machine config (`version: v1alpha1`), applied from the NoCloud seed. A `#cloud-config` file leaves the node in maintenance mode.

The certificates in `init/` and `talosconfig` were generated for this lab. They are fine to publish with the example, and useless anywhere else.

The disk is the image factory nocloud image for Talos 1.14.7, with `console=tty1` and `console=hvc0` so both the screen and `vz node console` show the console. `eth0` is the virtio NIC (`net.ifnames=0`). The install disk in the machine config is `/dev/vda`.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
