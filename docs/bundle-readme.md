# Pentium Rust Linux musl toolchain

Self-contained Rust toolchain that cross-compiles **spotsulf** for the legacy
gen2/gen3 analyser hardware (AMD Geode LX800, old Celeron): Rust target
`i586-unknown-linux-musl`, i.e. a **static 32-bit x86 Linux binary that uses no
SSE, no SSE2 and no CMOV**. It needs no rustup, no network access and no
Linux C compiler once extracted. Exact versions and checksums: `MANIFEST.json`.

## Activate

| Shell              | Command                              |
|--------------------|--------------------------------------|
| bash / zsh         | `. /path/to/this/directory/env.sh`   |
| PowerShell         | `. C:\path\to\this\directory\env.ps1` |
| cmd.exe            | `call C:\path\to\this\directory\env.cmd` |

The script puts `rust/bin` and `tools/bin` first in `PATH` and tells cargo to
link the i586 target with `rust-lld`.

## Build spotsulf

    cd spotsulf
    cargo build --release --target i586-unknown-linux-musl --features pc104,optolink

The binary is `target/i586-unknown-linux-musl/release/spotsulf`: copy it to
the device. Audit it with `cargo objdump --release --target
i586-unknown-linux-musl -- -d | grep -E 'xmm|cmov'` (no output expected).

## Contents

- `rust/`: Rust compiler and Cargo, with rustfmt, clippy, llvm-tools,
  rust-src and the `i586-unknown-linux-musl` standard library.
- `tools/bin/`: cargo-binutils (`cargo objdump`, `cargo size`, `rust-*`).
- `licenses/`: licence texts of the shipped tools.

## Limits

Only pure-Rust dependencies can be built: there is no C cross compiler in the
bundle, so crates that compile C code (`cc` build scripts, `*-sys`) fail.

## Host requirements

The host cargo links build scripts and proc-macros with the system linker:
Xcode Command Line Tools on macOS, `gcc` (or `cc`) on Linux, and Build Tools
for Visual Studio ("Desktop development with C++") on Windows.

## Check the files

    sha256sum -c SHA256SUMS          # Linux, Git Bash
    shasum -a 256 -c SHA256SUMS      # macOS

Full documentation: https://github.com/sctg-development/pentium-rust-linux-musl-toolchain
