# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/) (see "Versioning" in README.md).
The release workflow publishes the section whose heading matches the tag.

## [0.1.1] - 2026-12-22

### Changed

- Documentation, image label and file comments now name the analyser platforms
  by generation (gen2, gen3). The toolchain itself is unchanged: same Rust,
  cargo-binutils and target as 0.1.0.

## [0.1.0] - 2026-12-21

### Added

- First toolchain bundle to cross-compile spotsulf for the legacy gen2/gen3
  hardware (AMD Geode LX800, old Celeron): target `i586-unknown-linux-musl`,
  static 32-bit x86 binaries without SSE, SSE2 or CMOV.
- Rust 1.100.1 with rustfmt, clippy, llvm-tools, rust-src and the
  `i586-unknown-linux-musl` standard library, without rustup.
- Linking with the `rust-lld` of the Rust sysroot and the musl start files
  shipped in rust-std: no C cross compiler, no sysroot, no Docker needed on
  any host. Activation scripts export the cargo linker setting.
- cargo-binutils 0.4.0 built from source with `--locked`.
- `MANIFEST.json` and `SHA256SUMS` in every bundle; activation scripts for
  bash/zsh, PowerShell and cmd.exe.
- Smoke test that builds a reference program with the extracted archive and
  fails when the binary is not a static 32-bit x86 ELF or contains any
  SSE/SSE2/CMOV instruction (with a Pentium 4 build as positive control).
- CI on macOS Intel and Apple silicon, Windows x64, Ubuntu 26.04 x64 and
  arm64, with build-provenance attestations.
- Multi-platform Docker image `sctg/pentium-rust-linux-musl-toolchain`
  (linux/amd64, linux/arm64), attested.

[0.1.0]: https://github.com/sctg-development/pentium-rust-linux-musl-toolchain/releases/tag/v0.1.0
[0.1.1]: https://github.com/sctg-development/pentium-rust-linux-musl-toolchain/releases/tag/v0.1.1
