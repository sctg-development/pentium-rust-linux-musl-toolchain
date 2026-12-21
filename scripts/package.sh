#!/usr/bin/env bash
# Package a built bundle into its release archive and write the checksum.
#
# Usage: scripts/package.sh BUNDLE_DIR OUT_DIR
#
# Output (file names are part of the public contract, see README):
#   OUT_DIR/pentium-rust-linux-musl-toolchain-<version>-<host>.tar.xz  (macOS, Linux)
#   OUT_DIR/pentium-rust-linux-musl-toolchain-<version>-<host>.zip     (Windows)
#   OUT_DIR/<archive>.sha256   ("<digest>  <file name>", sha256sum format)
# The path of the archive is printed on stdout for the calling workflow.
#
# Why tar.xz/zip: xz gives the smallest download for the LLVM-heavy Rust
# toolchain, and every macOS/Linux tar can read it; Windows users expect a zip
# that Explorer can open without extra software.

set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

[ $# -eq 2 ] || die "usage: $0 BUNDLE_DIR OUT_DIR"
BUNDLE="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
HOST="$(detect_host)"
VERSION="$(tr -d ' \r\n' < "$BUNDLE/VERSION")"
BASE="$BUNDLE_NAME-$VERSION-$HOST"

# The archive always contains a single top-level directory named after the
# archive, whatever the build directory was called: extracting two versions
# side by side can never mix their files.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
# Copying into the stage keeps the original bundle untouched.
cp -R "$BUNDLE" "$STAGE/$BASE"

if is_windows "$HOST"; then
  ARCHIVE="$OUT/$BASE.zip"
  rm -f "$ARCHIVE"
  # 7-Zip is preinstalled on the Windows runners and is much faster than
  # PowerShell's Compress-Archive on the ~15k files of the toolchain.
  (cd "$STAGE" && 7z a -tzip -mx=9 -bd "$(native_path "$ARCHIVE")" "$BASE" >/dev/null)
else
  ARCHIVE="$OUT/$BASE.tar.xz"
  # GNU tar (Linux) can normalise ownership and file order, which makes the
  # archive layout independent of the build machine; BSD tar (macOS) does
  # not support these flags, so it falls back to a plain archive.
  if tar --version 2>/dev/null | grep -q 'GNU tar'; then
    tar_flags=(--sort=name --owner=0 --group=0 --numeric-owner)
  else
    tar_flags=()
  fi
  # ${arr[@]+...}: Bash 3.2 (macOS) treats an empty array as unset under -u.
  (cd "$STAGE" && tar ${tar_flags[@]+"${tar_flags[@]}"} -cf - "$BASE") \
    | xz -T0 -9 > "$ARCHIVE"
fi

(cd "$OUT" && printf '%s  %s\n' "$(sha256_of "$ARCHIVE")" "$(basename "$ARCHIVE")" \
   > "$(basename "$ARCHIVE").sha256")
log "packaged $(basename "$ARCHIVE") ($(du -h "$ARCHIVE" | cut -f1))"
echo "$ARCHIVE"
