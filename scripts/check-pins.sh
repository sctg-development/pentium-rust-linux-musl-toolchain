#!/usr/bin/env bash
# Consistency checks that do not need a build (fast CI gate).
#
# Usage: scripts/check-pins.sh [TAG]
#
# * smoke-test/rust-toolchain.toml must name the same Rust version and target
#   as toolchain/versions.env: the spotsulf repository copies that file, and
#   a drift would mean "works with the bundle, breaks with rustup" (or the
#   opposite) for the developers who do not use the bundle.
# * With TAG (e.g. v1.2.3, as given by a release): the tag must equal the
#   VERSION file and CHANGELOG.md must have a section for it, so that a
#   release can never be cut with stale metadata or empty release notes.

set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
load_versions

toolchain_file="$REPO_ROOT/smoke-test/rust-toolchain.toml"
toolchain_channel="$(sed -n 's/^channel = "\(.*\)"$/\1/p' "$toolchain_file")"
[ "$toolchain_channel" = "$RUST_VERSION" ] \
  || die "smoke-test/rust-toolchain.toml pins $toolchain_channel, versions.env pins $RUST_VERSION"
grep -q "targets = \[\"$RUST_TARGET\"\]" "$toolchain_file" \
  || die "smoke-test/rust-toolchain.toml does not target $RUST_TARGET"

# env.sh hard-codes the cargo linker variable name, which is derived from
# the triple: catch a target change that forgot to update the activation
# scripts, otherwise users would silently lose their linker setting.
env_var="CARGO_TARGET_$(echo "$RUST_TARGET" | tr 'a-z-' 'A-Z_')_LINKER"
for script in env.sh env.ps1 env.cmd; do
  grep -q "$env_var" "$REPO_ROOT/env/$script" \
    || die "env/$script does not set $env_var (target $RUST_TARGET)"
done

version="$(tr -d ' \r\n' < "$REPO_ROOT/VERSION")"
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || die "VERSION '$version' is not X.Y.Z"

if [ $# -ge 1 ] && [ -n "$1" ]; then
  tag_version="$(normalize_version "$1")"
  [ "$tag_version" = "$version" ] || die "tag $1 does not match VERSION $version"
  grep -q "^## \[$version\]" "$REPO_ROOT/CHANGELOG.md" \
    || die "CHANGELOG.md has no '## [$version]' section"
fi

log "pins are consistent (bundle $version, Rust $RUST_VERSION, target $RUST_TARGET)"
