# Installation

This page lists what vz needs, the two ways to install it, and how to check that it works.

## Requirements

| Requirement | Why | Check |
|---|---|---|
| A Mac with Apple silicon | vz runs arm64 VMs with Apple's [Virtualization framework](https://developer.apple.com/documentation/virtualization) | `uname -m` prints `arm64` |
| macOS 27 or newer | vz uses APIs that are new in macOS 27 ([vmnet](https://developer.apple.com/documentation/vmnet) networks, [DiskImageKit](https://developer.apple.com/documentation/DiskImageKit), Accessory Access) | `sw_vers -productVersion` |
| Disk space | A cloud image is a few GB once unpacked; overlays grow as guests write | `df -h ~` |
| Xcode 27 or its Command Line Tools | Only to build from source | `swift --version` |

Optional:

- **`qemu-img`** (`brew install qemu`). When it is on your `PATH` (or in `/opt/homebrew/bin` or
  `/usr/local/bin`), vz uses it to convert qcow2 images (Ubuntu, Fedora, AlmaLinux, Rocky).
  Without it vz uses its own built-in converter, so this is not required.
- **An M3 or newer chip**, only if you want nested virtualization (KVM inside a VM).

> [!NOTE]
> Intel Macs are not supported, and guests must be arm64 operating systems.

## Install

### Release tarball

1. Download `vz-darwin-arm64.tar.gz` and `checksums.txt` from the
   [latest release](https://github.com/rayanparsa/vz/releases/latest) into a temporary folder.
   These links always point at the newest release:

   ```bash
   tmp="$(mktemp -d)"
   curl -fL --output-dir "$tmp" -O https://github.com/rayanparsa/vz/releases/latest/download/vz-darwin-arm64.tar.gz
   curl -fL --output-dir "$tmp" -O https://github.com/rayanparsa/vz/releases/latest/download/checksums.txt
   ```

   For one version, use `https://github.com/rayanparsa/vz/releases/download/<tag>/<file>`,
   for example `.../download/v1.0.0/vz-darwin-arm64.tar.gz`.

2. Check the download, unpack it there and try it:

   ```bash
   (cd "$tmp" && shasum -a 256 -c checksums.txt)
   tar -xzf "$tmp/vz-darwin-arm64.tar.gz" -C "$tmp"
   "$tmp/bin/vz" --version
   ```

3. Install it into `/usr/local` the way `make install` does, then delete the temporary folder.
   `/usr/local/bin` is already on your `PATH`:

   ```bash
   sudo rm -rf /usr/local/share/vz
   sudo install -d /usr/local/bin /usr/local/share/vz
   sudo install -m 0755 "$tmp/bin/vz" /usr/local/bin/vz
   sudo cp -R "$tmp/share/vz/." /usr/local/share/vz/
   rm -rf "$tmp"
   vz --version
   ```

   Removing `/usr/local/share/vz` first drops example labs that an older version had. To install
   without `sudo`, use a prefix you own whose `bin` is on your `PATH`, such as `~/.local`, in
   place of `/usr/local`.

Scripts can find the newest release with the GitHub API. It returns the tag, the release
notes and the download URL of each file:

```bash
curl -fsSL https://api.github.com/repos/rayanparsa/vz/releases/latest | jq -r .tag_name
```

The archive has the same layout as `make install`: `bin/vz` and `share/vz/` (the JSON
Schema, the example labs, `LICENSE` and `README.md`). vz finds `share/vz` through the path
`../share/vz` next to its binary, so always install `bin` and `share` into the same prefix.

> [!TIP]
> If macOS refuses to open a binary you downloaded with a web browser, remove the quarantine
> flag: `sudo xattr -d com.apple.quarantine /usr/local/bin/vz`. Downloads made with `curl`
> do not get that flag.

### From source

```bash
git clone https://github.com/rayanparsa/vz.git
cd vz
make release                 # build and sign .build/release/vz, as yourself
sudo make install            # copy it to /usr/local
```

`make install` copies the binary to `$(PREFIX)/bin` and the schema and examples to
`$(PREFIX)/share/vz`. `PREFIX` defaults to `/usr/local`; use another one without `sudo`:

```bash
make install PREFIX="$HOME/.local"
```

> [!WARNING]
> Never run `make release` or `make build` with `sudo`. It leaves root-owned files in `.build` and
> every later build fails with "Operation not permitted". If that already happened:
> `sudo chown -R "$(id -un)" .build`.

To work on vz itself, see [Building and testing](../development/building-and-testing.md).

## Check your setup

```bash
vz --version             # for example 1.0.0 (commit b7a1fb7, release #3); dev for a source build
vz schema | head -3      # finds the bundled JSON Schema
vz image ls              # lists the images vz can pull
```

vz only starts VMs when its binary is signed with the `com.apple.security.virtualization`
entitlement. All three install methods do this. To check:

```bash
codesign --display --entitlements - "$(command -v vz)"
```

The output must contain `com.apple.security.virtualization`. If it does not, `vz up` stops
with a message that tells you so.

## Shell completion

vz is built with swift-argument-parser, which can print completion scripts:

```bash
mkdir -p ~/.zsh/completions
vz --generate-completion-script zsh > ~/.zsh/completions/_vz
# then in ~/.zshrc, before compinit:  fpath=(~/.zsh/completions $fpath)
```

`bash` and `fish` work the same way.

## Editor support for lab files

Lab files can start with a modeline for editors that use the YAML language server (for example
VS Code with the Red Hat YAML extension):

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/rayanparsa/vz/refs/heads/main/schema/27.json
```

That URL is the schema's `$id`. To work offline, or to be sure the schema matches your vz
version, save a local copy and point the modeline at it:

```bash
vz schema > lab.schema.json
```

```yaml
# yaml-language-server: $schema=./lab.schema.json
```

You get completion, hover help and errors for unknown keys while you type. `vz validate`
checks much more than the schema can, so still run it.

## Where vz keeps its files

Everything vz writes for you lives under `~/.vz` (or `$VZ_HOME`): pulled images,
download cache, the state of each lab and the list of running labs. See
[Files and environment](../reference/files-and-environment.md).

## Uninstall

| Installed with | Remove with |
|---|---|
| Tarball | `sudo rm -rf /usr/local/bin/vz /usr/local/share/vz` |
| `make install` | `sudo make uninstall` (with the same `PREFIX`) |

Stop your labs first (`vz ls` lists them). To also delete images, caches and all lab state:

> [!CAUTION]
> `rm -rf ~/.vz` deletes every pulled image and every node's disk overlay. Anything you
> changed inside your VMs is gone.

## See also

- [Quick start](quick-start.md)
- [Troubleshooting](../troubleshooting.md)
- [Building and testing](../development/building-and-testing.md)
