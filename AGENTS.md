# AGENTS.md

Guidance for AI coding agents (and humans new to the code) working on vz. Read this before
changing anything. User documentation is in [docs/](docs/README.md); this file is about working
on the code.

## Project in one paragraph

vz is a Swift command-line tool for macOS 27 on Apple silicon. It reads a declarative lab
file (`lab.yaml`) and turns it into running VMs (Virtualization.framework: Linux and other UEFI guests, and experimental
macOS guests), virtual switches (vmnet networks) and
point-to-point cables (socketpairs). `vz up` starts a detached background
process that owns the VMs; every other command talks to it over a Unix socket in the lab's state
directory. vz describes infrastructure only: it never configures anything inside a guest
except through the first-boot data (`init`) the user provides.

## Repository map

| Path                        | What it holds                                                                                        |
|-----------------------------|------------------------------------------------------------------------------------------------------|
| `Sources/CLI/`           | CLI: argument parsing (swift-argument-parser), composition root                                      |
| `Sources/CLI/Terminal/`  | Human output: `Term` (messages, grids, trees), `LiveSteps` (spinners, progress), help screens, entry |
| `Sources/CLI/Commands/`  | One file per command group: `Lifecycle`, `Status`, `Access`, `RuntimeChanges`, `Images`, `Housekeeping` (`shutdown`, `clean`), `Completion` (the command and the custom completions), `Tools` |
| `Sources/LabCore/`       | Model, YAML loading, validation, state directory, control protocol. No Apple VM APIs                 |
| `Sources/LabImages/`     | Download, checksum and unpack (tar.xz, qcow2, xz). Knows no OS and no lab                            |
| `Sources/LabRuntime/`    | The engine: builds VMs from parts, switches, links, consoles, displays, control server. Knows no OS  |
| `Sources/LabOS/`         | `Platforms/`: one adapter per machine type. `Images/`: one image maker per catalog image (pull only) |
| `schema/27.json` | JSON Schema of the lab file (also bundled, printed by `vz schema`)                               |
| `examples/`                 | 34 example labs; each is a folder with `lab.yaml`, `README.md` and `init/`                           |
| `Tests/`                    | swift-testing suites per target; YAML fixtures in `Tests/LabCoreTests/Fixtures/`                  |
| `scripts/`                  | `sign.sh` (ad-hoc sign with the entitlement), `check-examples.sh` (schema check), `schema-doc.py` (writes docs/reference/schema.md) |
| `site/`                     | The website: VitePress, built from `docs/` and `examples/`. `npm run dev` in `site/` serves it locally |
| `docs/`                     | User, reference, architecture and contributor documentation                                          |

`Sources/CLI/Resources/` contains symlinks to `schema/27.json` and `examples/`.
Edit the originals, never the links.

## Commands

```bash
make build          # swift build (debug) and ad-hoc sign .build/debug/vz
make release        # the same in release configuration
make test-core      # Core, Images and OS tests: no VM, no entitlement, fast. Run this first
make test           # every test, including LabRuntimeTests (needs macOS 27), then re-sign
make lint           # swift format lint
make format         # swift format --in-place
make schema-check   # validate examples and fixtures against the schema (needs check-jsonschema), check docs/reference/schema.md
make schema-doc     # regenerate docs/reference/schema.md from the schema (never edit that file by hand)
make check          # lint, test-core, schema-check and the repository rules: what CI checks, without VMs
```

Run the built binary as `.build/debug/vz`.

> [!CAUTION]
> `vz shutdown` and `vz clean` act on every lab of the user, not on one lab file. Test them
> with `VZ_HOME` set to a short scratch folder (the control socket path must stay under 104
> bytes), so they only see your test labs. Rebuilding re-signs `.build/debug/vz` in place: a lab
> started from that binary can be killed. Check `ps` for the binary a lab runs before you rebuild.

> [!WARNING]
> Never run `swift build`, `make build` or `make release` with `sudo`. Root-owned files in `.build`
> break every later build (`sudo chown -R "$(id -un)" .build` fixes it). Only `make install` needs
> `sudo`.

> [!IMPORTANT]
> Virtualization.framework refuses to run a binary without the `com.apple.security.virtualization`
> entitlement, and `swift test` re-links the debug binary without it. Build with `make`, not bare
> `swift build`, when you need a binary that starts VMs. The Makefile signs after every build and test.

Do not start real labs (`vz up`) unless the task needs it: that boots VMs, creates vmnet
networks and downloads images. Prefer unit tests and `vz validate`.

## Architecture rules

The targets form layers. Each one depends only on the layers below it:

```text
vz (CLI)    composition root: wires image makers, fetcher and platforms
LabOS        platforms (one per machine type) and image makers (one per image)
LabRuntime   the engine: builds VMs from parts, knows no OS
LabImages    download, verify, unpack; knows no OS and no lab
LabCore      model, lab file, validation, state
```

Keep these invariants:

- **The node describes hardware; the platform knows the machine.** A node's `platform`
  (`generic` by default, or `apple`) is looked up in `PlatformTable`, and only that platform's
  adapter (`Sources/LabOS/Platforms/`) knows what differs between machine types: validation,
  the `MachinePlan` (firmware, console, display, first-boot setup, install step), the files
  `node reset` deletes, and host limits. No other code checks which platform or OS a node runs:
  no `if apple`, no `if macOS`, anywhere.
- **No per-OS branches in the engine.** `LabRuntime` sees platforms only through the
  `MachinePlan` it gets from the injected `MachinePlanner`.
- **Image makers only prepare files.** `Sources/LabOS/Images/` has one maker per catalog
  image: how to fetch it and turn it into a file a node lists under `disks`. A maker never builds
  a VM, and the lab file has no `image` key.
- **Makers are independent.** A maker never imports or calls another maker. Shared behavior
  within a family (two Debian releases) goes into a helper in that family's file, not a base class.
- **`Composition.swift` is the only place that knows concrete platforms, image makers and
  services.** Lower layers never build their own collaborators.
- **`LabCore` has no Apple VM APIs** (no Virtualization, vmnet, DiskImageKit, AppKit).
- **`LabImages` has no dependencies on the other targets.**
- **No product name in code.** Types, functions, modules and files never contain the tool's name.
  Messages, paths and variable names use `Product` ([`Sources/LabCore/Product.swift`](Sources/LabCore/Product.swift)):
  `"\(Product.name) up"`, `Product.dataDirectory`, `Product.environment("HOME")`. Renaming the tool
  means changing that file, `Package.swift`, the Makefile and the docs.
- **Runtime code runs on the main actor.** `VZVirtualMachine` objects belong to the queue that
  created them.
- **The lab process must survive its clients.** It ignores `SIGPIPE` and `SIGHUP`; a client that
  goes away may only end its own connection.

Details: [docs/architecture/overview.md](docs/architecture/overview.md),
[docs/architecture/vm-assembly.md](docs/architecture/vm-assembly.md).

## Conventions

### Lab file

The lab file is a public, versioned format. Treat changes to it like API changes.

- Decoding is strict: every model type lists its `CodingKeys` (with `CaseIterable`) and calls
  `rejectUnknownKeys`. Optional keys use `decode(_:default:)` with the documented default.
- The schema (`schema/27.json`) uses `additionalProperties: false` everywhere and must
  match the Swift model exactly.
- Rules that decoding cannot express go in `Validator.swift`. Validation collects every issue
  instead of stopping at the first one. Each issue has a path in the file (`nodes[2].interfaces[1].attach`) and a
  message that says how to fix it.
- Use errors for things that cannot work and warnings for things that might surprise.

Adding a key touches the model, the schema, the validator, the runtime, tests, the reference docs
and usually example 22 or 23. Checklist:
[docs/development/adding-a-lab-file-key.md](docs/development/adding-a-lab-file-key.md).

### OS images and platforms

Adding an image is one maker file in `Sources/LabOS/Images/` and one line in
`StandardImages.all`. Mark it `.experimental("reason")` until it has been boot-tested. Checklist:
[docs/development/adding-an-os-image.md](docs/development/adding-an-os-image.md).

Adding a machine type (only when Apple's Virtualization adds one) is one adapter in
`Sources/LabOS/Platforms/`, one line in `StandardPlatforms.all` and the schema's `platform`
enum. An OS that boots on the generic machine never needs a platform. Checklist:
[docs/development/adding-a-platform.md](docs/development/adding-a-platform.md).

### CLI output

- Every command supports `--json`. Human output goes through `Term` and `Screen` (`Sources/CLI/Terminal/`): never
  write escape codes or `print` human text directly. JSON goes through
  `Output.json` / `Output.jsonObject` with sorted keys. Never mix the two in one run.
- Failures print once and exit 1: use `global.fail(...)` or `Term.failure(...)`, which return an
  error ArgumentParser will not print again.
- Success messages list the useful next commands (`next:`), so users learn the workflow.
- Destructive commands (`node reset`, `destroy`) ask for confirmation and need `--yes` when stdin
  is not a terminal.

### Examples

Example labs follow fixed conventions (subnet `10.(100+NN).0.0/24`, MACs `52:54:00:NN:<node>:<nic>`,
login `lab`/`lab`) so any of them can run at the same time. See
[docs/development/writing-examples.md](docs/development/writing-examples.md). Run
`make schema-check` after editing any `lab.yaml`.

## Tests

- swift-testing (`import Testing`, `@Test`, `#expect`). Put tests in the target that owns the code.
- `LabCoreTests`, `LabImagesTests` and `LabOSTests` must not need a VM, the network or
  the entitlement. Network access in the image fetcher goes through the `Downloading` protocol so
  tests can replace it.
- `LabRuntimeTests` needs macOS 27 and a signed test binary. CI does not run it.
- A new validation rule gets a test in `ValidatorTests.swift`. A new loader behavior gets one in
  `LoaderTests.swift`, with a fixture in `Fixtures/valid` or `Fixtures/invalid` when useful.

CI runs on every pull request. [`ci.yml`](.github/workflows/ci.yml): strict format lint (on Linux), a build
with warnings as errors (`CI` is set, see `Package.swift`), the three fast test targets, a smoke
test of the CLI, a release build, the schema and example checks, `scripts/check-repo.sh` (em
dashes, AI attribution) and internal links. [`security.yml`](.github/workflows/security.yml):
zizmor and gitleaks on every pull request, CodeQL weekly and on demand. Run `make check` before pushing to catch most of it locally.

Workflows pin every action to a commit SHA with the version in a comment; Dependabot updates them.

## Style

- swift-format with the repository's `.swift-format`: 4 spaces, 120 columns, one argument per line
  when a call wraps. Run `make format` before committing.
- New source files start with a short header comment that says what the file is for, like most
  existing ones.
- Comments explain why, not what. Keep them short.
- Messages and docs use plain, short sentences. Name the exact command, key or file the user
  should change.
- Do not use the em dash character anywhere (code, comments, docs, commit messages). Use a comma,
  colon, parentheses or a plain hyphen.
- Do not add a third-party dependency without discussing it first. The CLI depends on
  swift-argument-parser and Yams only.

## Documentation

Update the docs in the same change as the behavior:

| You changed                    | Update                                                                                                                        |
|--------------------------------|-------------------------------------------------------------------------------------------------------------------------------|
| A command or flag              | [docs/reference/cli.md](docs/reference/cli.md) and the guide that uses it                                                     |
| A lab file key                 | [docs/reference/lab-file.md](docs/reference/lab-file.md), the schema (with a description), `make schema-doc`, a guide           |
| A validation rule              | [docs/reference/validation.md](docs/reference/validation.md)                                                                  |
| An OS image                    | [docs/guides/images.md](docs/guides/images.md)                                                                                |
| A platform                     | [docs/reference/lab-file.md](docs/reference/lab-file.md#platform), [adding a platform](docs/development/adding-a-platform.md) |
| Files or environment variables | [docs/reference/files-and-environment.md](docs/reference/files-and-environment.md)                                            |
| The control socket             | [docs/architecture/control-protocol.md](docs/architecture/control-protocol.md)                                                |
| A common error message         | [docs/troubleshooting.md](docs/troubleshooting.md)                                                                            |

## Commits and pull requests

- Small, focused commits with imperative subjects ("Add nvme bus to disks").
- No AI attribution: no `Co-Authored-By` trailers for AI tools, no "Generated with" lines.
- Never commit runtime state or images: `.vz/`, `*.asif`, `images/`, `dev/` are ignored for
  a reason.
- Do not tag releases unless asked. `Product.version`, `commit` and `run` stay `"dev"`, `""`, `""`: the release workflow sets them from the tag. See
  [docs/development/releasing.md](docs/development/releasing.md).
