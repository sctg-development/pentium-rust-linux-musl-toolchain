# shellcheck shell=bash
# Activate the Pentium Rust Linux musl toolchain in the current shell (bash or zsh;
# also Git Bash on Windows). Source it, do not execute it:
#
#     . /path/to/pentium-rust-linux-musl-toolchain-X.Y.Z-<host>/env.sh
#
# What it does and why:
# * Prepends rust/bin (rustc, cargo, rustfmt, clippy) and tools/bin
#   (cargo-objdump, cargo-size, rust-* ...) to PATH. Prepending guarantees
#   that a rustup installation already in PATH (~/.cargo/bin) cannot shadow
#   the pinned compiler.
# * Tells cargo to link i586-unknown-linux-musl with rust-lld. Without this,
#   cargo would look for a Linux `cc`, which does not exist on macOS and
#   Windows. The variable is an environment override, so a project needs no
#   .cargo/config.toml of its own to cross-compile. rustc finds rust-lld in
#   its own sysroot; it does not have to be in PATH.
# * Does NOT set CARGO_HOME: the crate registry cache stays in ~/.cargo, so
#   the bundle directory remains read-only and can be shared between users.
# * Exports PENTIUM_TOOLCHAIN_ROOT/VERSION/TARGET so that build scripts and
#   CI can assert which bundle they run with and which triple to build for.
# * Idempotent: sourcing it twice does not duplicate PATH entries.

# Locate this file. BASH_SOURCE works in bash; zsh exposes the sourced file
# through the %x prompt escape. The zsh-only expansion is evaluated only when
# running under zsh, so bash never sees it at run time.
if [ -n "${BASH_VERSION:-}" ]; then
  _pentium_self="${BASH_SOURCE[0]}"
elif [ -n "${ZSH_VERSION:-}" ]; then
  # shellcheck disable=SC2296
  _pentium_self="${(%):-%x}"
else
  _pentium_self="${PENTIUM_TOOLCHAIN_ROOT:-.}/env.sh"
fi

PENTIUM_TOOLCHAIN_ROOT="$(cd "$(dirname "$_pentium_self")" && pwd)"
PENTIUM_TOOLCHAIN_VERSION="$(cat "$PENTIUM_TOOLCHAIN_ROOT/VERSION")"
PENTIUM_TARGET="i586-unknown-linux-musl"
export PENTIUM_TOOLCHAIN_ROOT PENTIUM_TOOLCHAIN_VERSION PENTIUM_TARGET

case ":$PATH:" in
  *":$PENTIUM_TOOLCHAIN_ROOT/rust/bin:"*) ;;
  *) PATH="$PENTIUM_TOOLCHAIN_ROOT/rust/bin:$PENTIUM_TOOLCHAIN_ROOT/tools/bin:$PATH" ;;
esac
export PATH

# Cargo reads CARGO_TARGET_<TRIPLE>_LINKER with the triple upper-cased and
# dashes turned into underscores.
export CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER=rust-lld

# A RUSTUP_TOOLCHAIN inherited from the caller would only matter if a rustup
# proxy were reached; unsetting it avoids confusing diagnostics in that case.
unset RUSTUP_TOOLCHAIN _pentium_self
