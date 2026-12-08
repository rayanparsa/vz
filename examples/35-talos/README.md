# 35 Talos cluster

Six machines and one network for a Talos Linux Kubernetes cluster you set up with talosctl, like real hardware.

## What you practice

- Booting the Talos metal disk into maintenance mode, with no first-boot data
- Generating machine configs with `talosctl gen config` and applying them over the network
- A highly available control plane: three etcd members behind a shared virtual IP
- Taking a kubeconfig and running workloads with kubectl

vz only provides the machines, their disks and the network. Everything inside Talos is done with talosctl, as on bare metal.

## Topology

```mermaid
flowchart LR
    mac(["Mac"])
    sw_mgmt{{"switch mgmt<br/>10.135.0.0/24<br/>NAT to the internet<br/>VIP 10.135.0.10"}}
    mac --- sw_mgmt
    n_cp1["cp1<br/>control plane"]
    sw_mgmt ---|"10.135.0.11"| n_cp1
    n_cp2["cp2<br/>control plane"]
    sw_mgmt ---|"10.135.0.12"| n_cp2
    n_cp3["cp3<br/>control plane"]
    sw_mgmt ---|"10.135.0.13"| n_cp3
    n_w1["worker1"]
    sw_mgmt ---|"10.135.0.21"| n_w1
    n_w2["worker2"]
    sw_mgmt ---|"10.135.0.22"| n_w2
    n_w3["worker3"]
    sw_mgmt ---|"10.135.0.23"| n_w3
```

| Node | Image | CPUs / memory | Address | Role |
|---|---|---|---|---|
| `cp1`, `cp2`, `cp3` | `talos-1.14.7` | 2 / 3GiB each | 10.135.0.11 to .13 | control plane, etcd |
| `worker1`, `worker2`, `worker3` | `talos-1.14.7` | 2 / 2GiB each | 10.135.0.21 to .23 | worker |

The lab needs 15GiB of memory. The switch hands out the addresses above by DHCP reservation. 10.135.0.10 is not reserved: the control planes share it as the Kubernetes API address.

## Before you start

```bash
vz image pull disk talos
```

Install talosctl and kubectl. See [Install talosctl](https://docs.siderolabs.com/talos/v1.14/getting-started/talosctl); its version should match Talos 1.14.7. kubectl: `brew install kubectl`.

## Run it

```bash
cd examples/35-talos
vz up
vz node console cp1     # maintenance mode: "talosctl apply-config --insecure --nodes 10.135.0.11 ..."
```

Generate the configs. [`patches/all.yaml`](patches/all.yaml) sets the install image and the kubelet subnet, [`patches/controlplane.yaml`](patches/controlplane.yaml) the shared VIP:

```bash
talosctl gen config talos https://10.135.0.10:6443 \
  --config-patch @patches/all.yaml \
  --config-patch-control-plane @patches/controlplane.yaml
```

This writes `controlplane.yaml`, `worker.yaml` and `talosconfig` (ignored by git). They hold your cluster's secrets.

Apply a config to each node, with its hostname:

```bash
for n in 1 2 3; do
  talosctl apply-config --insecure -n 10.135.0.1$n -f controlplane.yaml \
    --config-patch "{apiVersion: v1alpha1, kind: HostnameConfig, auto: 'off', hostname: cp$n}"
  talosctl apply-config --insecure -n 10.135.0.2$n -f worker.yaml \
    --config-patch "{apiVersion: v1alpha1, kind: HostnameConfig, auto: 'off', hostname: worker$n}"
done
```

Point talosctl at the control planes (not the VIP: it needs etcd) and bootstrap etcd once. If `bootstrap` says it is not available yet, run it again a few seconds later:

```bash
export TALOSCONFIG=$PWD/talosconfig
talosctl config endpoint 10.135.0.11 10.135.0.12 10.135.0.13
talosctl config node 10.135.0.11
talosctl bootstrap
talosctl health
```

## Try it

```bash
talosctl kubeconfig kubeconfig
export KUBECONFIG=$PWD/kubeconfig      # server: https://10.135.0.10:6443
kubectl get nodes -o wide
kubectl create deployment hello --image=nginx --replicas=3
kubectl get pods -o wide               # one pod on each worker
talosctl -n 10.135.0.21 dashboard      # or vz node display worker1
```

Fail over the API: stop the control plane that holds the VIP. Another one takes the address and kubectl keeps working.

```bash
talosctl -n 10.135.0.11,10.135.0.12,10.135.0.13 get addresses | grep 10.135.0.10
vz node stop cp1
kubectl get nodes                      # cp1 NotReady, the API still answers
vz node restart cp1
```

## Notes

The disk is the image factory metal image for Talos 1.14.7 with `console=tty0` and `console=hvc0`, so the display and `vz node console` both show the console. The NIC is `enp0s1` and the system disk is `/dev/vda`. Nodes keep their config on their overlay disk across `vz down` and `vz up`.

To start over, `vz destroy --yes` and `vz up` give six nodes in maintenance mode again. Generate new configs, since the old ones belong to the old cluster.

## Clean up

```bash
vz down
vz destroy --yes   # deletes the overlays and state of this lab
```
