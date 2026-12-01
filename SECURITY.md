# Security policy

## Report a vulnerability

Please do not open a public issue for a security problem. Report it privately through
[GitHub's private vulnerability reporting](https://github.com/rayanparsa/vz/security/advisories/new)
(Security tab > Report a vulnerability). Only the maintainers see the report.

Include what you can:

- `vz version` and `sw_vers`
- What an attacker can do, and what they need first (a local account, a crafted lab file, a
  malicious image server, a guest VM, ...)
- Steps to reproduce, or a proof of concept
- The smallest `lab.yaml` that shows the problem, if one is needed

You can expect a first answer within a week. Once the problem is confirmed, the fix and the
advisory are released together, and you are credited in the advisory unless you prefer not to be.

## Supported versions

Fixes go into the next release. Only the [latest release](https://github.com/rayanparsa/vz/releases/latest)
is supported: upgrade before reporting if you can.

## What is in scope

vz runs as your user, without root, and starts VMs on your Mac. These are security problems:

- **Escaping the lab.** A guest, or a lab file, that reads or writes files on the Mac outside what
  the lab file shares (`shares:`, disks, `init:`), or runs code on the Mac.
- **The control socket.** Another local user, or a process that should not, controlling a lab
  through `<state>/control.sock`.
- **Image downloads.** A pull that accepts a file whose checksum does not match the list the
  distribution publishes, or that writes outside the images directory.
- **Lab files from others.** A `lab.yaml` from an example or a stranger that does something
  `vz validate` and the documentation do not make clear: deleting files, reading files outside
  its folder, exposing ports to the network.
- **The release.** A tarball or `checksums.txt` that does not match what the
  [release workflow](.github/workflows/release.yml) built from the tag.

These are not vz vulnerabilities:

- Bugs in a guest operating system, in Apple's Virtualization framework or in vmnet. Report those
  to the distribution or to Apple. Tell us too if vz should work around them.
- A VM that can reach the network: switches with `nat4: true` and port forwards do that on purpose.
- Anything that needs the attacker to already run code as your user on the Mac.

## How the project protects itself

- Every pull request is built and tested by [CI](.github/workflows/ci.yml), and scanned by
  CodeQL, zizmor and gitleaks ([security workflow](.github/workflows/security.yml)).
- GitHub Actions are pinned to commit SHAs and kept up to date by Dependabot.
- Images come straight from each distribution's own servers and are checked against the checksum
  list it publishes. vz has no download server of its own.
- The [OpenSSF Scorecard](https://scorecard.dev/viewer/?uri=github.com/rayanparsa/vz) rates these
  practices publicly.
