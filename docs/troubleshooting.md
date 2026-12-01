# Troubleshooting

Find the message you see, or the symptom, and follow the fix. Messages are quoted as vz prints
them, with names and numbers replaced by placeholders such as `<node>`.

> [!TIP]
> The background lab process writes everything it does to `lab.log` in the lab's state
> directory: `~/.vz/state/<lab>/lab.log` by default. When a lab misbehaves, read that first.
> `vz up` prints its last 40 lines when startup fails.

## First checks

```bash
vz version                                    # which vz
sw_vers -productVersion                           # macOS 27 or newer?
uname -m                                          # arm64?
codesign -d --entitlements - "$(command -v vz)" | grep virtualization
vz validate                                   # is the lab file valid?
```

## Installing and building

<details>
<summary><code>this vz binary is not signed with the com.apple.security.virtualization entitlement</code></summary>

Virtualization.framework only runs binaries signed with that entitlement. Builds made with plain
`swift build` or `swift test` do not have it. Rebuild with `make build` (or `make release`), or sign
an existing binary:

```bash
./scripts/sign.sh .build/debug/vz entitlements.plist
```

</details>

<details>
<summary>Build fails with "Operation not permitted"</summary>

`.build` has files owned by root, from a build under `sudo`. Fix it once, then never build with
`sudo` again (only `make install` needs it):

```bash
sudo chown -R "$(id -un)" .build
```

</details>

<details>
<summary><code>the JSON Schema resource is missing</code> or <code>bundled examples are missing</code></summary>

An installed vz looks for `../share/vz/schema` and `../share/vz/examples` next to its
binary. Keep `bin/` and `share/` together when you move a release, or reinstall. A development
build uses the SwiftPM resource bundle: rebuild with `make build`.

</details>

## Starting a lab

<details>
<summary><code>lab '&lt;lab&gt;' is already running (pid &lt;pid&gt;). Stop it with vz down.</code></summary>

A lab with this state directory is running. Use it, or stop it with `vz down`. Two different
labs need different `name`s (or `state` directories).

</details>

<details>
<summary><code>lab failed to start</code>, <code>a node stopped during startup</code> or <code>every node stopped during startup</code></summary>

The lines printed after the message come from `lab.log`. Common causes:

- A disk file does not exist: `node '<node>': disk file not found: <path>`. Pull the image
  (`vz image pull <name>`) or fix `path`. vz only creates a missing file when the disk
  has a `size` and no `overlay`.
- The guest powered itself off. Check the console log (`consoleLog: true`, then
  `vz node logs <node>`) or open the display (`vz node display <node>`).
- A vmnet error, see [Networking](#networking) below.

</details>

<details>
<summary><code>timed out waiting for the lab to start</code></summary>

`vz up` waits up to 180 seconds for every node to reach `running`. Look at the log file named
in the message. A very slow disk (for example a base image on a network share) is one cause; the
`cache: true` disk option can help there.

</details>

<details>
<summary><code>the state directory path is too long for its control socket</code></summary>

Unix socket paths are limited to 104 bytes on macOS, and the socket lives in the state directory.
`vz validate` and `vz up` report it before anything starts.
Use a shorter `state:` path in the lab file, a shorter `--state`, a shorter lab name, or a shorter `$VZ_HOME`.

</details>

<details>
<summary><code>cpus &lt;n&gt; is more than this Mac allows</code></summary>

Lower `cpus` for that node. The limit is the number of CPUs Virtualization.framework allows on
your Mac.

</details>

<details>
<summary><code>nested virtualization is not supported on this Mac (needs M3 or newer)</code></summary>

Remove `nestedVirtualization: true`, or run the lab on a Mac with an M3 chip or newer.
`vz validate` warns about this before you start.

</details>

<details>
<summary><code>Rosetta is not installed. Run: softwareupdate --install-rosetta</code></summary>

Install Rosetta on the Mac with that command, or remove `rosetta: true`.

</details>

<details>
<summary><code>init not found</code> or <code>init directory has no user-data</code></summary>

`init:` is resolved relative to the lab file. It must be a file (used as `user-data`) or a folder
that contains a file named exactly `user-data`. See [cloud-init](guides/cloud-init.md).

</details>

<details>
<summary><code>share '&lt;tag&gt;' folder not found</code></summary>

The `path` of a share must be an existing folder on the Mac, relative to the lab file or absolute.
Create it, or fix the path.

</details>

<details>
<summary><code>size &lt;size&gt; is smaller than the base image</code> or <code>the disk is already &lt;size&gt;; it cannot shrink</code></summary>

On an overlay disk, `size` is the size the guest sees. It can only be larger than the base image,
and it can grow later but never shrink. Raise `size`, or remove it. To go back to a smaller disk,
reset the node (this deletes its overlay):

```bash
vz down
vz node reset <node> --yes
```

</details>

<details>
<summary><code>USB passthrough failed</code> or <code>USB device &lt;id&gt; is not connected</code></summary>

USB passthrough uses Accessory Access, which needs the
`com.apple.developer.accessory-access.usb` entitlement and a Developer ID signature. Builds from
source and the release tarball are ad-hoc signed and cannot claim USB devices. Remove the `usb:` list to run
the lab. If you do have a suitably signed build, check that the device is plugged in and that
`vendorId`/`productId` match.

</details>

## Networking

<details>
<summary><code>vmnet: ... failed: general failure (VMNET_FAILURE)</code>, <code>out of resources (VMNET_MEM_FAILURE)</code> or <code>Internet Sharing is busy</code></summary>

Usually another running lab already uses the same subnet, or a lab that just stopped has not
released it yet. Check `vz ls`, give each lab its own `ipv4Subnet`, or wait a few seconds and
run `vz up` again.

</details>

<details>
<summary><code>access denied (VMNET_INVALID_ACCESS)</code></summary>

The binary is not signed with its entitlement. See the first entry under
[Installing and building](#installing-and-building).

</details>

<details>
<summary><code>node ls</code> shows no address</summary>

vz finds addresses from the Mac's DHCP reservations and lease file. A NIC without a reservation
shows nothing until the guest has asked for an address. Wait for the first boot to finish, then
try again. If it never appears:

- Is the NIC on a switch with `dhcp: true` (the default)? Links have no DHCP.
- Does the guest configure that NIC? With several NICs, write a `network-config` that matches
  each NIC by MAC. See [cloud-init](guides/cloud-init.md).
- Check `vz port` and `connected:`: an unplugged NIC gets no address.

</details>

<details>
<summary><code>macOS's DHCP server no longer holds its reservation</code> (or "dropped the reservation" after <code>node restart</code>)</summary>

The reservation is missing from `/etc/bootptab`, so the guest gets a pool address instead. This
happens when a node restarts (`vz node restart`, or a reboot inside the guest) while another
NAT lab is running: macOS's Internet Sharing rewrites `/etc/bootptab` from the lab it was
started for and leaves out the other lab's reservations ([#1](https://github.com/rayanparsa/vz/issues/1)).
`vz node restart` warns a few seconds after the restart when this happened.

`vz down` and `vz up` create the switch again and put the reservation back. Until the cause is
fixed, avoid restarting or rebooting nodes of a lab while another NAT lab runs.

</details>

<details>
<summary><code>is using &lt;ip&gt;, not its reservation &lt;ip&gt;: the guest's DHCP client id is not its MAC</code></summary>

vmnet matches DHCP reservations by MAC, but some guests (Debian, for example) send a DUID as
their DHCP client id instead. Tell the guest to use its MAC, in `network-config`:

```yaml
version: 2
ethernets:
  mgmt:
    match: { macaddress: "52:54:00:30:01:00" }
    set-name: mgmt
    dhcp4: true
    dhcp-identifier: mac
```

Then `vz down`, `vz node reset <node> --yes` so cloud-init runs again, and `vz up`.

</details>

<details>
<summary>Port forwarding works on the Mac's switch address but not on <code>localhost</code></summary>

For TCP rules vz also listens on `127.0.0.1` and `::1`. If another program already uses that
port, `lab.log` says `localhost:<port> (127.0.0.1) is already in use; leaving that address to
vmnet`. Free the port or pick another `hostPort`. UDP rules are only forwarded by vmnet.

</details>

<details>
<summary>A VM has no internet access</summary>

- The switch needs `nat4: true` (or `nat6: true` for IPv6). Without NAT it is host-only.
- With `dhcp: false`, the guest needs a static address, a gateway (the Mac's address, the first
  in the subnet) and DNS. See [example 04](../examples/04-static-addressing/).
- Links never route to the internet. A node that only has links needs a router node with NAT.

</details>

## Consoles and displays

<details>
<summary>The console window is empty</summary>

The console replays the most recent output when you attach, then shows new output. If the guest
is idle, press <kbd>Enter</kbd> to get a fresh login prompt. If nothing ever appears, the OS may
not use the virtio serial console: open the display instead with `vz node display <node>`.
A `platform: apple` (macOS) node has no serial console at all. Use `vz node display <node>`, or SSH.

</details>

<details>
<summary><code>could not open a &lt;app&gt; window</code></summary>

`vz node console` opens Terminal, or the app named in `$VZ_TERMINAL`. Check that the name
is an installed app that can open `.command` files, for example `VZ_TERMINAL=iTerm`.

</details>

<details>
<summary><code>node '&lt;node&gt;' has no display: the lab file says displays: []</code></summary>

Remove `displays: []` (a node gets one 1280x800 display by default), or list a display. Then
restart the lab.

</details>

<details>
<summary>The display window stays black on Debian</summary>

The `debian-13` and `debian-12` images use Debian's small cloud kernel, which has no driver for
the virtio GPU. Use `debian-13-generic` (full kernel) for anything that needs a screen, and log in
on the serial console otherwise.

</details>

<details>
<summary><code>has no console log for boot &lt;n&gt;</code></summary>

Console logs are only written with `consoleLog: true` on the node. Add it and start the lab
again. vz starts a new log file each time the lab starts the node: `--boot 0` is the newest
file, `--boot 1` the one before. A reboot inside the guest keeps writing to the same file.

</details>

## Images

<details>
<summary><code>does not match its published checksum. The mirror may be updating; try again later.</code></summary>

The download was damaged or the mirror is between releases. vz deleted the partial file. Try
again later.

</details>

<details>
<summary><code>is not in the checksum list; the release may have moved</code> or <code>download failed: HTTP 404</code></summary>

The distribution moved or renamed the file. Update vz. If it still fails, please
[open an issue](CONTRIBUTING.md) with the output of `vz image pull`.

</details>

<details>
<summary>After pulling an image again, a node no longer boots or its files look corrupt</summary>

An overlay only stores the blocks the guest changed, on top of the exact base it was made from.
`vz image pull --force` (or a newer release) replaces the base, and old overlays no longer
match it. Reset the nodes that use the image:

```bash
vz down
vz node reset <node> --yes
```

</details>

<details>
<summary><code>No space left on device</code> inside the guest</summary>

An overlay disk is 10GiB by default (more if you set `size`). Check what the guest sees and uses:

```bash
df -h /        # in the guest
```

If `/` is still the size of the image (about 3GiB), the guest did not grow its file system:
cloud-init's `growpart` runs on boot, so check `cloud-init status --long`. If the disk is simply
full, raise `size` on that disk in `lab.yaml` and restart the node; disks only grow:

```yaml
  - { path: ~/.vz/images/debian-13-genericcloud-arm64.raw, overlay: true, size: 64GiB }
```

```bash
vz node restart <node>
```

</details>

## Commands

<details>
<summary><code>lab '&lt;lab&gt;' is not running. Start it with vz up.</code></summary>

Runtime commands (`node ls`, `node console`, `link`, `port`, ...) need a running lab. Check that
you are in the right folder or pass `-f <lab file>`; `vz ls` lists running labs and their files.

</details>

<details>
<summary><code>pass --yes to confirm</code></summary>

`node reset` and `destroy` ask before deleting. In a script, CI, or anywhere stdin is not a
terminal, pass `--yes`.

</details>

<details>
<summary><code>lab '&lt;lab&gt;' is running. Run vz down before reset.</code></summary>

A node's disks cannot be reset while the lab runs. Stop the lab first.

</details>

<details>
<summary><code>node '&lt;node&gt;' is not part of this running lab</code></summary>

The lab was started with only some nodes (`vz up <node>...`), or the node was added to the
lab file after the lab started. Changes to the lab file take effect at the next `vz up`.

</details>

## Still stuck?

Open an issue with:

- `vz version` and `sw_vers -productVersion`
- your `lab.yaml` (and the `init` files, if relevant)
- the output of the command that failed
- `~/.vz/state/<lab>/lab.log`

See [Contributing](CONTRIBUTING.md#a-good-bug-report) for how to report bugs.

## See also

- [FAQ](faq.md)
- [Validation reference](reference/validation.md)
- [Files and environment](reference/files-and-environment.md)
