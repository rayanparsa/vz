---
layout: home

hero:
  name: vz
  text: Declarative VM and network labs on macOS
  tagline: Describe virtual machines, switches and cables in one YAML file. vz up builds them in under a second.
  actions:
    - theme: brand
      text: Quick start
      link: /docs/getting-started/quick-start
    - theme: alt
      text: Examples
      link: /examples/
    - theme: alt
      text: GitHub
      link: https://github.com/rayanparsa/vz

features:
  - title: Whole labs
    details: Nodes, NAT and host-only switches, and VM-to-VM cables you can unplug while everything runs. One file to commit, share and review.
  - title: Native and fast
    details: Built on Apple's Virtualization, vmnet and DiskImageKit. No QEMU, no root, no driver, no daemon.
  - title: Images from the source
    details: vz image pull downloads Debian, Ubuntu, Fedora and more from their own servers and checks their published checksums.
  - title: Copy-on-write disks
    details: Every node boots from a private overlay of a shared image. vz node reset gives a clean disk back.
  - title: Made for scripts
    details: Every command speaks --json, exit codes are reliable, and lab files are checked against a JSON Schema.
  - title: 32 example labs
    details: From one VM to OSPF, BGP, VLANs, WireGuard, k3s and an Ansible control node, all able to run at the same time.
---

<div class="vz-home">

## Install

```bash
curl -fsSL https://github.com/rayanparsa/vz/releases/latest/download/vz-darwin-arm64.tar.gz | sudo tar -xz -C /usr/local
```

Apple silicon with macOS 27. See [Installation](/docs/getting-started/installation).

## A lab in one file

![vz up starts two routers, vz node ls shows their NICs, vz link down unplugs the cable between them](../docs/assets/vz-lab.svg)

## Images straight from the source

![vz image pull debian-13 downloads from cloud.debian.org and verifies it against Debian's SHA512SUMS](../docs/assets/vz-image-pull.svg)

</div>
