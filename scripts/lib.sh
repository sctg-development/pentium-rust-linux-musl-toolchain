# shellcheck shell=bash
# Shared helpers for build-toolchain.sh, package.sh, smoke-test.sh and
# check-pins.sh.
#
# This file is sourced, never executed. It must work in four environments:
# macOS (Bash 3.2 from the system, BSD userland), Linux (GNU userland),
# Windows Git Bash on the GitHub runner (MSYS path conversion!) and the
# Ubuntu build stage of the Docker image. Hence: no Bash 4 features
# (associative arrays, ${var,,}), no GNU-only flags without a fallback.

# Absolute path of the repository root, whatever the caller's cwd is.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

# Product name used for archive and directory names. Kept here so that a
# rename touches a single line.
BUNDLE_NAME="pentium-rust-linux-musl-toolchain"
export BUNDLE_NAME

# log/die: prefixed messages on stderr so that they stand out in CI logs and
# never pollute the stdout of functions used in command substitutions.
log() { printf '[toolchain] %s\n' "$*" >&2; }
die() { printf '[toolchain] ERROR: %s\n' "$*" >&2; exit 1; }

# load_versions: import toolchain/versions.env into the environment.
# `set -a` exports every assignment so that child processes (Python manifest
# writer, cargo) see the pins without us listing them one by one.
load_versions() {
  set -a
  # shellcheck source=../toolchain/versions.env
  . "$REPO_ROOT/toolchain/versions.env"
  set +a
}

# detect_host: print the Rust host triple of the machine running the script.
# Only the five hosts the project supports are recognised; anything else is
# a hard error rather than a best guess, because a wrong triple would
# produce a bundle that silently does not run on the target machine.
detect_host() {
  local os arch
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os/$arch" in
    Darwin/x86_64)              echo "x86_64-apple-darwin" ;;
    Darwin/arm64)               echo "aarch64-apple-darwin" ;;
    Linux/x86_64)               echo "x86_64-unknown-linux-gnu" ;;
    Linux/aarch64 | Linux/arm64) echo "aarch64-unknown-linux-gnu" ;;
    MINGW64*/x86_64 | MSYS*/x86_64 | CYGWIN*/x86_64)
                                echo "x86_64-pc-windows-msvc" ;;
    *) die "unsupported host $os/$arch" ;;
  esac
}

# is_windows HOST: true when the triple targets Windows (exe suffix, zip
# archives, MSYS path conversion).
is_windows() { case "$1" in *-windows-*) return 0 ;; *) return 1 ;; esac; }

# exe_suffix HOST: ".exe" on Windows, empty elsewhere.
exe_suffix() { if is_windows "$1"; then echo ".exe"; fi; }

# native_path PATH: convert a POSIX path to the form native programs expect.
# On Git Bash, rustup-init.exe and cargo.exe are native Windows programs:
# MSYS converts command-line arguments that look like paths, but not
# arbitrary environment variables, so RUSTUP_HOME/CARGO_HOME must be given
# in Windows form explicitly. `cygpath -m` yields C:/foo/bar, which both
# native tools and MSYS tools accept.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi
}

# sha256_of FILE: print only the hex digest. sha256sum exists on Linux and
# Git Bash; macOS ships shasum (Perl) instead.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# find_python: print a Python >= 3.11 interpreter (tomllib is required by
# write_manifest.py). On Windows `python3` may be the Microsoft Store stub,
# so each candidate is actually executed before being accepted.
find_python() {
  local candidate
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 \
       && "$candidate" -c 'import sys, tomllib; sys.exit(sys.version_info < (3, 11))' >/dev/null 2>&1; then
      echo "$candidate"
      return 0
    fi
  done
  die "Python >= 3.11 is required to write the manifest"
}

# normalize_version VERSION: accept "v1.2.3" (git tag) or "1.2.3".
normalize_version() { echo "${1#v}"; }
