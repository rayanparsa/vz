---
layout: home
title: vz
titleTemplate: Network labs on your Mac, from one file
---

<div class="vz-home">

<div class="vz-hero">
<p class="vz-label">vz · network labs for macOS</p>
<div class="vz-hero-row">
<h1 class="vz-title">Network labs on your Mac,<br><span>from one YAML file.</span></h1>
<div class="vz-hero-side">
<p class="vz-lead">Describe real virtual machines, the switches between them and the cables you can pull. <code>vz up</code> starts the whole lab in under a second, with only what ships in macOS.</p>
<div class="vz-actions">
  <a class="vz-button vz-button-brand" href="/vz/docs/getting-started/quick-start">Quick start</a>
  <a class="vz-button" href="/vz/examples/">Examples</a>
</div>
<p class="vz-meta">Open source, Apache-2.0 · macOS 27 on Apple silicon</p>
</div>
</div>
</div>

<div class="vz-install">
<span class="vz-label">Install</span>

```bash
curl -fsSL https://github.com/rayanparsa/vz/releases/latest/download/vz-darwin-arm64.tar.gz | sudo tar -xz -C /usr/local
```

</div>

<div class="vz-panel">
<div class="vz-panel-file">
<p class="vz-label">1 · Describe <span>lab.yaml</span></p>

```yaml
schemaVersion: 27
name: two-routers

nodes:
  - name: r1
    disks:
      - path: ~/.vz/images/debian-13-genericcloud-arm64.raw
        overlay: true
    init: ./init/r1
    interfaces:
      - { name: mgmt, attach: switch/mgmt }
      - { name: p2p, attach: link/r1-r2 }

  - name: r2
    disks:
      - path: ~/.vz/images/debian-13-genericcloud-arm64.raw
        overlay: true
    init: ./init/r2
    interfaces:
      - { name: mgmt, attach: switch/mgmt }
      - { name: p2p, attach: link/r1-r2 }

links:
  # a cable between two NICs
  r1-r2: { mtu: 9000 }

switches:
  # a vmnet network; the Mac is on it too
  mgmt: { nat4: true, ipv4Subnet: 10.30.0.0/24 }
```

</div>
<div class="vz-panel-run">
<p class="vz-label">2 · Run <span>vz up</span></p>
<img src="../docs/assets/vz-lab.svg" alt="vz up starts routers r1 and r2 in under half a second, vz node ls shows their NICs and addresses, and vz link down r1-r2 unplugs the cable between them">
<p class="vz-label vz-topology-label">The lab it builds</p>
<img class="vz-light-only vz-topology" src="../docs/assets/two-routers-light.svg" alt="The Mac is on switch mgmt (10.30.0.0/24, NAT). Routers r1 and r2 each plug their mgmt NIC into the switch, and a cable, link r1-r2 with MTU 9000, joins their p2p NICs.">
<img class="vz-dark-only vz-topology" src="../docs/assets/two-routers-dark.svg" alt="The Mac is on switch mgmt (10.30.0.0/24, NAT). Routers r1 and r2 each plug their mgmt NIC into the switch, and a cable, link r1-r2 with MTU 9000, joins their p2p NICs.">
</div>
</div>

<div class="vz-facts">
  <div><p class="vz-label">Speed</p><strong>0.6 s</strong><span>To start a lab of three VMs on an M3 Pro. Then the guests boot.</span></div>
  <div><p class="vz-label">Size</p><strong>6 MB</strong><span>One native arm64 binary, written in Swift.</span></div>
  <div><p class="vz-label">Installs</p><strong>Nothing else</strong><span>No QEMU, daemon or kernel extension, and it runs without root. Only frameworks that ship with macOS.</span></div>
</div>

<div class="vz-section">
<div class="vz-section-head">
<p class="vz-label">What it's for</p>
<h2 class="vz-heading">Real networks,<br><span>on your desk.</span></h2>
<p class="vz-section-lead">For network engineers, infrastructure and DevOps engineers, students and homelabbers who want several real machines wired together, without a server rack or a cloud account.</p>
</div>
<div class="vz-uses">
  <a href="/vz/examples/16-ospf-failover/"><p class="vz-label">Break things on purpose</p><strong>Pull a cable, watch OSPF converge.</strong><span><code>vz link down</code> unplugs a cable while every VM runs. Plug it back with <code>vz link up</code>.</span></a>
  <a href="/vz/examples/28-ansible-control/"><p class="vz-label">Test automation</p><strong>Run Ansible, Terraform and kubectl against real machines.</strong><span>Real NICs, VLANs and firewalls, not mocks. Every command has <code>--json</code> and reliable exit codes.</span></a>
  <a href="/vz/examples/30-leaf-spine-bgp/"><p class="vz-label">Reproduce a topology</p><strong>Leaf-spine, DMZ, site-to-site VPN.</strong><span>Commit the lab file next to the configs it tests, and start the same lab on any Apple silicon Mac.</span></a>
</div>
</div>

<div class="vz-section">
<div class="vz-section-head">
<p class="vz-label">Compare</p>
<h2 class="vz-heading">Topologies like containerlab.<br><span>Full VMs, native on the Mac.</span></h2>
<p class="vz-section-lead">Other tools run one VM well. vz describes the whole network: machines, switches and the cables between them, with official images straight from each distribution and from Apple. The last rows show what it does not do.</p>
</div>
<div class="vz-compare">
  <table>
    <thead><tr><th></th><th class="vz-us">vz</th><th>containerlab</th><th>Lima</th><th>Tart</th><th>Vagrant</th><th>UTM</th><th>QEMU</th><th>Parallels</th></tr></thead>
    <tbody>
      <tr><th>Networks from a file</th><td class="y vz-us">✓</td><td class="y">✓</td><td class="p">–</td><td class="n">✗</td><td class="y">✓</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td></tr>
      <tr><th>VM-to-VM cables</th><td class="y vz-us">✓</td><td class="y">✓</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td><td class="y">✓</td><td class="n">✗</td></tr>
      <tr><th>No root, driver or daemon</th><td class="y vz-us">✓</td><td class="n">✗</td><td class="p">–</td><td class="y">✓</td><td class="p">–</td><td class="y">✓</td><td class="p">–</td><td class="n">✗</td></tr>
      <tr><th>VMs from a file</th><td class="y vz-us">✓</td><td class="y">✓</td><td class="y">✓</td><td class="n">✗</td><td class="y">✓</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td></tr>
      <tr><th>cloud-init first boot</th><td class="y vz-us">✓</td><td class="n">✗</td><td class="y">✓</td><td class="n">✗</td><td class="p">–</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td></tr>
      <tr><th>Apple Virtualization framework</th><td class="y vz-us">✓</td><td class="n">✗</td><td class="y">✓</td><td class="y">✓</td><td class="p">–</td><td class="y">✓</td><td class="n">✗</td><td class="p">–</td></tr>
      <tr><th>macOS guests</th><td class="y vz-us">✓</td><td class="n">✗</td><td class="p">–</td><td class="y">✓</td><td class="p">–</td><td class="y">✓</td><td class="n">✗</td><td class="y">✓</td></tr>
      <tr><th>Windows guests</th><td class="n vz-us">✗</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td><td class="p">–</td><td class="y">✓</td><td class="y">✓</td><td class="y">✓</td></tr>
      <tr><th>x86 guests (emulated)</th><td class="n vz-us">✗</td><td class="n">✗</td><td class="y">✓</td><td class="n">✗</td><td class="p">–</td><td class="y">✓</td><td class="y">✓</td><td class="n">✗</td></tr>
      <tr><th>3D graphics</th><td class="n vz-us">✗</td><td class="n">✗</td><td class="n">✗</td><td class="n">✗</td><td class="p">–</td><td class="p">–</td><td class="p">–</td><td class="y">✓</td></tr>
    </tbody>
  </table>
</div>
<p class="vz-compare-note"><a href="/vz/docs/getting-started/comparison">Full comparison with 11 tools →</a></p>
</div>

<div class="vz-section">
<div class="vz-section-head">
<p class="vz-label">Examples</p>
<h2 class="vz-heading">34 labs<br><span>to start from.</span></h2>
<p class="vz-section-lead">Each is a folder with a lab file, first-boot config and a README that walks through it. They never overlap, so any of them can run at once. <code>vz init --example 14</code> copies one.</p>
</div>
<div class="vz-examples">
  <div>
    <p class="vz-label">Routing</p>
    <a href="/vz/examples/14-ospf-triangle/">OSPF triangle</a>
    <a href="/vz/examples/15-bgp-two-as/">BGP between two networks</a>
    <a href="/vz/examples/16-ospf-failover/">OSPF failover</a>
    <a href="/vz/examples/30-leaf-spine-bgp/">Leaf-spine fabric with BGP</a>
  </div>
  <div>
    <p class="vz-label">Switching</p>
    <a href="/vz/examples/18-vlan-trunk/">VLANs and a trunk</a>
    <a href="/vz/examples/19-bonding/">Link bonding</a>
    <a href="/vz/examples/17-jumbo-frames/">Jumbo frames</a>
    <a href="/vz/examples/20-ipv6-dual-stack/">IPv6 dual stack</a>
  </div>
  <div>
    <p class="vz-label">Services</p>
    <a href="/vz/examples/24-firewall-dmz/">Firewall with a DMZ</a>
    <a href="/vz/examples/27-wireguard-site-to-site/">WireGuard site to site</a>
    <a href="/vz/examples/25-dns-server/">DNS server</a>
    <a href="/vz/examples/26-load-balancer/">Load balancer</a>
  </div>
  <div>
    <p class="vz-label">Tools and clusters</p>
    <a href="/vz/examples/29-k3s-cluster/">Kubernetes with k3s</a>
    <a href="/vz/examples/35-talos/">Talos cluster</a>
    <a href="/vz/examples/28-ansible-control/">Ansible control node</a>
    <a href="/vz/examples/11-multi-distro/">Five distributions</a>
    <a href="/vz/examples/21-nat-gateway/">NAT gateway</a>
  </div>
</div>
<p class="vz-more"><a href="/vz/examples/">All 35 examples →</a></p>
</div>

<div class="vz-section">
<div class="vz-section-head">
<p class="vz-label">Guests</p>
<h2 class="vz-heading">Servers, desktops<br><span>and macOS guests.</span></h2>
<p class="vz-section-lead">Any arm64 system that boots with UEFI, and macOS on Apple's Mac machine. <code>vz node display</code> opens the screen in a window.</p>
</div>
<div class="vz-screens">
  <a href="/vz/examples/32-macos/"><img src="../examples/32-macos/screenshot.jpg" alt="A macOS 27 guest showing About This Mac: macOS Golden Gate 27.2.1 on an Apple M3 Pro (Virtual)"><span>macOS 27</span></a>
  <a href="/vz/examples/33-ubuntu-desktop/"><img src="../examples/33-ubuntu-desktop/screenshot.jpg" alt="Ubuntu 26.04 LTS with GNOME, showing the Welcome to Ubuntu screen"><span>Ubuntu 26.04 · GNOME</span></a>
  <a href="/vz/examples/34-fedora-desktop/"><img src="../examples/34-fedora-desktop/screenshot.jpg" alt="Fedora 44 with GNOME 50 in the activities overview"><span>Fedora 44 · GNOME</span></a>
  <a href="/vz/examples/09-linux-desktop/"><img src="../examples/09-linux-desktop/screenshot.jpg" alt="A Debian 13 Xfce desktop with a terminal"><span>Debian 13 · Xfce</span></a>
</div>
</div>

</div>
