# Pentium Rust Linux musl toolchain

Pinned, attested and self-contained toolchain to **cross-compile spotsulf for
the legacy gen2/gen3 analyser hardware**: AMD Geode LX800 (no SSE, no SSE2) and
old Celeron (no SSE2). It produces `i586-unknown-linux-musl` binaries: static,
32-bit x86, **with no SSE, SSE2 or CMOV instruction**.

Every developer, every CI job and every maintenance laptop builds spotsulf
with **exactly the same compiler**, downloaded as one archive that:

- works offline once extracted, from any directory, without rustup;
- needs **no Linux C compiler, no sysroot and no Docker** to cross-compile,
  even on macOS and Windows (linking is done by the `rust-lld` of the sysroot);
- lists the version, origin and sha256 of every component (`MANIFEST.json`)
  and of every file (`SHA256SUMS`);
- carries a signed SLSA build-provenance attestation that ties it to the
  GitHub Actions run and the commit of this repository that produced it;
- is **proven on every release** to emit no SSE/SSE2/CMOV instruction (see
  [Instruction-set guarantee](#instruction-set-guarantee)).

## Contents

| Component | Version | Why it is in the bundle |
|-----------|---------|-------------------------|
| Rust (rustc, cargo, std) | 1.100.1 | Host std + `i586-unknown-linux-musl` std (Pentium baseline) |
| rust-lld | with Rust | Links the i586 ELF on any host, with the musl start files and `libc.a` of rust-std |
| rustfmt, clippy | with Rust | Formatting and lints, as in spotsulf's CI |
| llvm-tools | with Rust | `llvm-objdump` & co, used for the instruction audit |
| rust-src | with Rust | Lets rust-analyzer index `core` |
| [cargo-binutils](https://github.com/rust-embedded/cargo-binutils) | 0.4.0 | `cargo size` (flash budget), `cargo objdump` (audit of the device binary) |

All pins live in [`toolchain/versions.env`](toolchain/versions.env).
Deliberately **not** included: rustup (see [docs/bundle-layout.md](docs/bundle-layout.md)),
rust-analyzer (use your editor's), a C cross compiler (see
[Limits](#limits)).

## Supported hosts

| Host | Rust triple | CI runner | Archive |
|------|-------------|-----------|---------|
| macOS Intel | `x86_64-apple-darwin` | `macos-15-intel` | `.tar.xz` |
| macOS Apple silicon | `aarch64-apple-darwin` | `macos-latest` | `.tar.xz` |
| Windows x64 | `x86_64-pc-windows-msvc` | `windows-latest` | `.zip` |
| Linux x64 (Ubuntu 26.04 LTS) | `x86_64-unknown-linux-gnu` | `ubuntu-26.04` | `.tar.xz` |
| Linux arm64 (Ubuntu 26.04 LTS) | `aarch64-unknown-linux-gnu` | `ubuntu-26.04-arm` | `.tar.xz` |
| Docker linux/amd64 + linux/arm64 | (Linux triples above) | `ubuntu-26.04`, `ubuntu-26.04-arm` | `sctg/pentium-rust-linux-musl-toolchain` |

Archive names: `pentium-rust-linux-musl-toolchain-<version>-<triple>.{tar.xz,zip}`, each
with a `.sha256` file; the release also has a combined `SHA256SUMS`. Whatever
the host, the **output is always the same**: an i586 Linux binary.

Host prerequisites: the system linker used by cargo for build scripts and
proc-macros (Xcode Command Line Tools on macOS, `gcc` or `cc` on Linux, Build
Tools for Visual Studio with "Desktop development with C++" on Windows), and
`git`, because spotsulf has a git dependency (`analyzer-core`).

## Install

Download the archive for your host from the
[releases](https://github.com/sctg-development/pentium-rust-linux-musl-toolchain/releases),
verify it (next section), extract it anywhere, then activate it in your shell.

```sh
# macOS / Linux
V=0.1.1
T=aarch64-apple-darwin        # see the table above
gh release download "v$V" -R sctg-development/pentium-rust-linux-musl-toolchain \
  -p "pentium-rust-linux-musl-toolchain-$V-$T.tar.xz*"
mkdir -p ~/opt && tar -xJf "pentium-rust-linux-musl-toolchain-$V-$T.tar.xz" -C ~/opt
. ~/opt/pentium-rust-linux-musl-toolchain-$V-$T/env.sh
rustc -vV && echo "$PENTIUM_TARGET"
```

```powershell
# Windows (PowerShell), after extracting the zip to C:\tools
. C:\tools\pentium-rust-linux-musl-toolchain-0.1.1-x86_64-pc-windows-msvc\env.ps1
# cmd.exe: call C:\tools\...\env.cmd
```

macOS: the binaries are not notarised. After a *browser* download, run
`xattr -dr com.apple.quarantine <extracted dir>` (downloads made with `gh` or
`curl` are not quarantined).

## Verify

```sh
# 1. Provenance: the archive was built by this repository's CI.
gh attestation verify pentium-rust-linux-musl-toolchain-0.1.1-aarch64-apple-darwin.tar.xz \
  --repo sctg-development/pentium-rust-linux-musl-toolchain

# 2. Integrity of the download (Linux: sha256sum, macOS: shasum -a 256).
sha256sum -c pentium-rust-linux-musl-toolchain-0.1.1-aarch64-apple-darwin.tar.xz.sha256

# 3. Integrity of every extracted file.
cd ~/opt/pentium-rust-linux-musl-toolchain-0.1.1-aarch64-apple-darwin && sha256sum -c --quiet SHA256SUMS

# Docker image (multi-platform manifest digest).
gh attestation verify oci://index.docker.io/sctg/pentium-rust-linux-musl-toolchain:0.1.1 \
  --repo sctg-development/pentium-rust-linux-musl-toolchain
```

Add `--signer-workflow sctg-development/pentium-rust-linux-musl-toolchain/.github/workflows/ci.yml`
to `gh attestation verify` to also pin the workflow file that signed it.

## Build spotsulf for the gen2/gen3 analysers

With the bundle activated (`env.sh`, `env.ps1` or `env.cmd`), from the
spotsulf repository:

```sh
cargo build --release --target i586-unknown-linux-musl --features pc104,optolink
```

The binary is `target/i586-unknown-linux-musl/release/spotsulf`: a static ELF
to copy to the device (`scp`, USB key...). The features are those of the legacy
PC104 stack; the `rpi` feature (Raspberry Pi) is not meant for this target.
Size and instruction checks:

```sh
cargo size --release --target i586-unknown-linux-musl -- -A
cargo objdump --release --target i586-unknown-linux-musl -- -d | grep -E 'xmm|cmov'   # no output
```

The activation script sets the cargo linker through an environment variable,
so spotsulf needs no `.cargo/config.toml`. Developers who prefer a checked-in
configuration (and rustup users, who do not use the bundle) can add:

```toml
# .cargo/config.toml of spotsulf
[build]
target = "i586-unknown-linux-musl"

[target.i586-unknown-linux-musl]
linker = "rust-lld"
```

Copy [`smoke-test/rust-toolchain.toml`](smoke-test/rust-toolchain.toml) too, so
that rustup users get the same compiler as the bundle.

## Docker

```sh
docker run --rm -v "$PWD":/work sctg/pentium-rust-linux-musl-toolchain:0.1.1 \
  cargo build --release --target i586-unknown-linux-musl --features pc104,optolink
```

Tags: `X.Y.Z` (one per release) and `latest`. The image is Ubuntu 26.04 with
the bundle in `/opt/pentium-rust-linux-musl-toolchain`, already on `PATH`, with the
linker variable set. The image architecture (amd64 or arm64) only decides
which machine compiles; the output is the same i586 binary.

## Instruction-set guarantee

The target `i586-unknown-linux-musl` has the original Pentium as its CPU
baseline, so the compiler never emits SSE, SSE2 or CMOV, and the prebuilt
standard library was compiled for the same baseline. This is checked rather
than assumed: on every host, [`scripts/smoke-test.sh`](scripts/smoke-test.sh)
builds a reference program with the **extracted archive** and fails when:

- the result is not a static 32-bit x86 ELF;
- `llvm-objdump` finds any `xmm`/`ymm` register, SSE move, `cmov`, `fcmov`,
  `fxsave` or fence instruction;
- or the *positive control* fails: the same program built with
  `-C target-cpu=pentium4` **must** be flagged, otherwise the audit itself is
  considered broken.

The same audit can be run on the real spotsulf binary (command above). On an
x86_64 Linux host the reference program is also executed.

## Limits

- **Pure-Rust dependencies only.** There is no i586 C compiler in the bundle,
  so a crate compiling C (a `cc` build script, a `*-sys` crate) fails to build.
  spotsulf with `pc104,optolink` is pure Rust today. If that changes, add a
  pinned C cross toolchain to the bundle (see
  [docs/bundle-layout.md](docs/bundle-layout.md)) rather than per-host packages.
- **Stay on the Pentium baseline.** Do not enable `-C target-cpu` or
  `target-feature` flags above it. A dependency that ships SSE2 code behind
  *runtime* detection (`is_x86_feature_detected!`) is safe on the device but
  is still flagged by the audit, because the instructions are in the binary:
  review such a case on purpose instead of silencing the audit.
- The i586 binary cannot run on macOS, Windows or arm64 Linux hosts: test it
  on the device, on an x86_64 Linux machine, or in an emulator.

## Versioning

The bundle follows [Semantic Versioning](https://semver.org), independently
of the Rust version (which `MANIFEST.json` records):

- **MAJOR**: a change that can break a spotsulf build (Rust edition or
  behaviour change requiring code changes, a tool removed or renamed, layout
  of the bundle or target changed);
- **MINOR**: a component upgraded or added (new Rust stable, ...);
- **PATCH**: packaging or CI fixes with identical component versions.

CI builds of non-tag commits are versioned `X.Y.Z-dev.<short sha>` and kept
as workflow artifacts only (they are attested too, except for pull requests).

## How to release

1. Bump the pins in `toolchain/versions.env` (and the `channel` of
   `smoke-test/rust-toolchain.toml` for a new Rust), update `VERSION` and add
   a `## [X.Y.Z] - YYYY-MM-DD` section to `CHANGELOG.md`.
2. Commit, push to `main` and wait for the CI to be green on the five hosts.
3. Tag and push:
   ```sh
   git tag -a vX.Y.Z -m "Pentium Rust Linux musl toolchain X.Y.Z"
   git push origin vX.Y.Z
   ```
4. The tag pipeline rebuilds and smoke-tests every host, attests every
   archive, creates the GitHub release (notes taken from `CHANGELOG.md`),
   then builds, pushes and attests the Docker image (`X.Y.Z` and `latest`).
   It refuses to run if the tag, `VERSION` and `CHANGELOG.md` disagree.

Requirements: the organisation secrets `DOCKER_USERNAME` and `DOCKER_PAT`
(Docker Hub token with read/write access to `sctg/pentium-rust-linux-musl-toolchain`)
must be available to this repository.

## Build locally

```sh
scripts/build-toolchain.sh --prefix "$PWD/bundle" --work "$PWD/work"
scripts/package.sh "$PWD/bundle" dist
scripts/smoke-test.sh "$PWD/bundle"
```

Prerequisites: a C linker for the host (see above), curl, git, tar/xz and
Python 3.11+ (on Windows, Git Bash). The build takes a few minutes, mostly the
Rust download.

## CI actions (versions looked up on 2026-12-21)

Every action is pinned to a full commit SHA; Dependabot proposes updates.

| Action | Version | Commit |
|--------|---------|--------|
| actions/checkout | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| actions/upload-artifact | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| actions/download-artifact | v8.0.2 | `9000827ccba6bdab643e8b6fd33ac0654aef8333` |
| actions/attest-build-provenance | v4.2.2 | `4d101475d8b20a2381f78447822ac1eab6504dd8` |
| docker/login-action | v4.8.0 | `8aa5831fb8d48d8f76594c7ddde61ae58019f550` |
| sctg-development/build-multi-arch-docker-action (reusable workflow) | v2 | `23672aaf1d55a3e02da758eeac1cdd0a59f65da8` |

The GitHub release is created with the preinstalled `gh` CLI rather than a
third-party release action.

## Repository layout

| Path | Role |
|------|------|
| `toolchain/versions.env` | every pinned version and checksum |
| `scripts/build-toolchain.sh` | builds the bundle for the current host |
| `scripts/write_manifest.py` | writes `MANIFEST.json` and `SHA256SUMS` |
| `scripts/package.sh` | creates the archive and its `.sha256` |
| `scripts/smoke-test.sh` | tests an extracted bundle, including the SSE audit |
| `scripts/check-pins.sh` | fast consistency gate (pins, tag, VERSION, CHANGELOG) |
| `env/` | activation scripts copied into each bundle |
| `smoke-test/` | dependency-free reference program built by the smoke test |
| `Dockerfile` | multi-platform image built from the same scripts |
| `.github/workflows/ci.yml` | build, test, attest, release, Docker |
| `docs/` | design notes ([index](docs/README.md)) |

## License

Apache License 2.0, see [LICENSE](LICENSE). The bundles redistribute Rust and
cargo-binutils (MIT/Apache-2.0); their licence texts are in `licenses/`.
