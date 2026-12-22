# Bundle layout and design decisions

## Layout

```
pentium-rust-linux-musl-toolchain-<version>-<host>/
├── env.sh  env.ps1  env.cmd   activation scripts (PATH, PENTIUM_*, cargo linker)
├── VERSION                    bundle version (X.Y.Z, or X.Y.Z-dev.<sha> for CI builds)
├── MANIFEST.json              versions, sources and sha256 of every component
├── SHA256SUMS                 sha256 of every file of the bundle (sha256sum -c format)
├── README.md                  end-user quick start (docs/bundle-readme.md)
├── rust/                      Rust toolchain = a complete rustc sysroot
│   ├── bin/                   rustc, cargo, rustdoc, rustfmt, cargo-fmt, clippy-driver, cargo-clippy
│   └── lib/rustlib/
│       ├── <host>/            host std, bin/rust-lld, bin/llvm-objdump & co (llvm-tools)
│       ├── i586-unknown-linux-musl/lib/   std + self-contained/ (musl crt*.o, libc.a, libunwind.a)
│       └── multirust-channel-manifest.toml, components
├── tools/
│   ├── bin/                   cargo-{objdump,size,nm,objcopy,strip,...}, rust-*
│   └── .crates2.json          cargo install ledger (read by the manifest writer)
└── licenses/                  licence texts of the shipped tools
```

## Why target i586-unknown-linux-musl

The gen2 and gen3 analysers run an AMD Geode LX800 (no SSE, no SSE2) or an old
Celeron (SSE but no SSE2). The common denominator is the original Pentium:

- **i586** is the Rust target whose baseline CPU is the Pentium: floating
  point goes through the x87 FPU, no MMX/SSE/SSE2, and no `cmov` (introduced
  with the Pentium Pro, and missing on some embedded x86 cores). The `i686`
  targets assume SSE2 and would crash with an illegal instruction.
- **musl, statically linked**: the binary has no dependency on the libc of the
  (old, vendor-patched) Linux of the device. Nothing but the kernel is needed.
- 64-bit atomics are available through `cmpxchg8b`, which every Pentium has.

The guarantee is **verified, not assumed**: `scripts/smoke-test.sh`
disassembles a binary built with the extracted bundle and fails when it
contains an SSE/SSE2/AVX/CMOV instruction. The same audit is run against a
build forced to `-C target-cpu=pentium4`, which must be flagged: this
control makes sure the audit cannot silently go blind.

The standard library is the official prebuilt `rust-std` (tier 2 target),
which is already compiled for that baseline; rebuilding it with
`-Zbuild-std` would require nightly and gains nothing.

## Why there is no C toolchain

rustc links musl targets in *self-contained* mode: rust-std ships the musl
start files (`crt1.o`, ...) and `libc.a`, and the Rust sysroot ships
`rust-lld`. `env.sh` sets `CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER=rust-lld`,
so a single, identical, relocatable bundle cross-links Linux binaries on
macOS, Windows and Linux without Homebrew, MSYS2, a sysroot or Docker.

The price: a dependency that compiles C code (`cc` build script, `*-sys`
crate) cannot be built, since there is no i586 C compiler. spotsulf with the
`pc104` and `optolink` features is pure Rust. `rppal` and `evdev` (feature
`rpi`) are Raspberry Pi only and are not part of the gen2/gen3 build. If a C
dependency ever becomes necessary, add a pinned `zig cc` or clang+musl
sysroot to the bundle rather than a per-host package.

## Why there is no rustup in the bundle

rustup is used at build time only, to download the pinned toolchain and verify
each component against the sha256 values of the channel manifest. The
toolchain directory is then moved to `rust/`. A rustc sysroot is located
relative to the `rustc` binary, so it works from any directory. Without
rustup:

- nothing can be auto-installed or updated behind the user's back (offline,
  reproducible);
- a `rust-toolchain.toml` in the spotsulf repository is ignored by the bundle
  (it still applies to developers who use rustup, which is why the smoke-test
  project carries one that `scripts/check-pins.sh` keeps in sync);
- `rustup target add` is not available: the bundle contains exactly the host
  standard library and `i586-unknown-linux-musl`.

## Why CARGO_HOME is not set

The activation scripts leave `CARGO_HOME` alone. The crate registry cache and
git checkouts (spotsulf depends on `analyzer-core` through git) therefore keep
using `~/.cargo`, and the bundle directory can stay read-only and shared (for
example in `/opt` or `C:\Program Files`).

## MANIFEST.json

| Key | Meaning |
|-----|---------|
| `target` | Rust target, CPU baseline and the instructions the bundle guarantees to avoid |
| `version`, `host` | bundle version and Rust host triple |
| `build.git_commit`, `build.ci_run`, `build.date` | provenance of the build (the signed attestation is the authoritative version) |
| `rustup_init` | version and pinned sha256 of the installer used at build time |
| `rust.version`, `rust.channel_manifest_sha256` | rustc release and digest of the channel manifest rustup verified against |
| `rust.components[]` | each installed component: name, target, upstream URL, upstream sha256 |
| `tools[]` | each tool: version, source (crates.io), crate sha256, sha256 of every shipped binary |

## Host-specific notes

- **Windows**: the tools are linked with a static C runtime (no Visual C++
  Redistributable needed). cargo itself still needs the MSVC linker to link
  build scripts and proc-macros of spotsulf's dependencies; the i586 binary
  is linked by `rust-lld` and needs no Visual Studio.
- **macOS**: binaries target macOS 11 or later (`MACOSX_DEPLOYMENT_TARGET`).
  They are not notarised: remove the quarantine attribute after a browser
  download (`xattr -dr com.apple.quarantine <dir>`).
- **Linux**: built on Ubuntu 26.04 LTS, therefore linked against its glibc;
  older distributions may refuse to run the tools. Use the Docker image there.
- **Running the result**: an i586 binary runs natively on x86_64 Linux (kernel
  32-bit compat) and on the device, not on macOS, Windows or arm64. The smoke
  test executes it only where the host can.
