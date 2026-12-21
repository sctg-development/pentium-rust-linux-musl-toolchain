#!/usr/bin/env bash
# Smoke-test an *extracted* toolchain bundle.
#
# Usage: scripts/smoke-test.sh BUNDLE_DIR
#
# CI runs this on the archive after extracting it to a different directory
# than the one it was built in: that is the cheapest proof that the bundle is
# relocatable and complete (nothing is silently picked up from the runner's
# own Rust installation, because the checks assert *which* binaries run).
#
# The decisive checks are 5 and 6: the produced binary must be a static
# 32-bit x86 ELF AND must not contain a single SSE/SSE2/CMOV instruction,
# since the AMD Geode LX800 and the oldest Celerons would die with an
# "illegal instruction" on them, in the field, long after the build.
#
# Network: the integrity, compiler and audit checks are offline. The smoke
# project has no dependency, so the whole script works without network.

set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
load_versions

[ $# -eq 1 ] || die "usage: $0 BUNDLE_DIR"
BUNDLE="$(cd "$1" && pwd)"
HOST="$(detect_host)"
EXE="$(exe_suffix "$HOST")"
TMP="$(mktemp -d)"
# Clean the scratch directory whatever the outcome; the bundle is never
# modified by this script.
trap 'rm -rf "$TMP"' EXIT

# --- 1. Integrity ------------------------------------------------------------
# Every file of the bundle must match SHA256SUMS (written at build time).
log "verifying SHA256SUMS"
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$BUNDLE" && sha256sum -c --quiet SHA256SUMS)
else
  (cd "$BUNDLE" && shasum -a 256 -c --quiet SHA256SUMS)
fi

# --- 2. Activation and compiler identity ----------------------------------------
# shellcheck source=../env/env.sh
. "$BUNDLE/env.sh"
[ "$PENTIUM_TOOLCHAIN_ROOT" = "$BUNDLE" ] || die "env.sh resolved the wrong root"
[ "$PENTIUM_TARGET" = "$RUST_TARGET" ] || die "env.sh targets $PENTIUM_TARGET, pins say $RUST_TARGET"
[ "$CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER" = "rust-lld" ] || die "env.sh does not select rust-lld"

# `command -v` must point into the bundle, otherwise a runner-provided rustc
# or cargo would make every following check meaningless.
for tool in rustc cargo rustfmt cargo-clippy cargo-objdump cargo-size rust-objdump; do
  found="$(command -v "$tool" || true)"
  case "$found" in
    "$BUNDLE"/*) ;;
    *) die "$tool resolves to '${found:-nothing}', not inside the bundle" ;;
  esac
done

log "checking rustc identity"
rustc_info="$(rustc -vV | tr -d '\r')"
printf '%s\n' "$rustc_info" >&2
echo "$rustc_info" | grep -qx "release: $RUST_VERSION" || die "unexpected rustc release"
echo "$rustc_info" | grep -qx "commit-hash: $RUST_COMMIT_HASH" || die "unexpected rustc commit"
echo "$rustc_info" | grep -qx "host: $HOST" || die "unexpected rustc host"
cargo --version >&2
cargo fmt --version >&2
cargo clippy --version >&2

# Direct paths to the LLVM tools of the sysroot: no dependency on the
# cargo-binutils wrappers for the audit itself, so a wrapper regression
# cannot hide an instruction-set regression.
LLVM_BIN="$BUNDLE/rust/lib/rustlib/$HOST/bin"
LLVM_OBJDUMP="$(native_path "$LLVM_BIN/llvm-objdump$EXE")"
LLVM_READOBJ="$(native_path "$LLVM_BIN/llvm-readobj$EXE")"
[ -x "$LLVM_BIN/llvm-objdump$EXE" ] || die "llvm-objdump missing from the sysroot (llvm-tools component)"

# --- 3. Offline cross-compilation without any dependency --------------------
# Proves that the i586 core/alloc/std are present in the sysroot and that
# rust-lld can link them with the bundled musl, with no C compiler involved.
log "offline std compilation for $RUST_TARGET"
printf 'fn main() { println!("{}", (std::env::args().count() as f64 * 1.5).sqrt()); }\n' > "$TMP/probe.rs"
rustc --edition 2024 --target "$RUST_TARGET" -O \
  -o "$(native_path "$TMP/probe")" "$(native_path "$TMP/probe.rs")" \
  -C linker=rust-lld

# --- 4. Reference project through cargo (the real workflow) -----------------
log "building the smoke-test project"
cp -R "$REPO_ROOT/smoke-test" "$TMP/proj"
rm -rf "$TMP/proj/target"
CARGO_HOME="$(native_path "$TMP/cargo-home")"
export CARGO_HOME
# Deliberately NO linker argument here: the linker must come from env.sh,
# which is the contract users rely on (step 2 asserted the variable).
(
  cd "$TMP/proj"
  cargo fmt --check
  # -D warnings: the bundle's clippy must accept the reference project.
  cargo clippy --locked --release --target "$RUST_TARGET" -- -D warnings
  cargo build --locked --release --target "$RUST_TARGET"
  cargo size --locked --release --target "$RUST_TARGET" -- -A
)
BIN="$TMP/proj/target/$RUST_TARGET/release/smoke-i586"
[ -s "$BIN" ] || die "the cross build produced no binary"

# --- 5. The binary must be a static 32-bit x86 ELF ------------------------------
log "checking the ELF headers"
headers="$("$LLVM_READOBJ" --file-headers --program-headers "$(native_path "$BIN")" | tr -d '\r')"
echo "$headers" | grep -q 'Class: 32-bit' || die "the binary is not a 32-bit ELF"
echo "$headers" | grep -q 'Machine: EM_386' || die "the binary is not an x86 (EM_386) ELF"
# A PT_INTERP header would mean a dynamic loader is required on the device,
# i.e. a dependency on the device's own libc: musl must be linked statically.
if echo "$headers" | grep -q 'PT_INTERP'; then die "the binary is dynamically linked"; fi

# --- 6. No instruction the Geode LX800 / old Celeron cannot execute -----------
# The pattern covers SSE/SSE2/AVX registers and moves, CMOV (absent from the
# original Pentium), x87 conditional moves (also P6+), fences and fxsave.
# MMX/3DNow are not listed: the compiler never emits them for this target.
log "auditing the instruction set (no SSE/SSE2/CMOV allowed)"
FORBIDDEN='\b(xmm[0-9]+|ymm[0-9]+|zmm[0-9]+|cmov[a-z]+|fcmov[a-z]*|movaps|movups|movdqa|movdqu|movss|movsd|addsd|mulsd|cvtsi2sd|pxor|fxsave|fxrstor|sfence|lfence|mfence)\b'
hits="$("$LLVM_OBJDUMP" -d --no-show-raw-insn "$(native_path "$BIN")" | grep -c -E "$FORBIDDEN" || true)"
[ "$hits" -eq 0 ] || die "$hits forbidden (SSE/CMOV) instructions in the i586 binary"

# Positive control: the same audit MUST flag code compiled for a Pentium 4.
# Without this, a broken pattern or a disassembler that fails silently would
# report "0 hits" forever and the audit would give a false sense of safety.
printf 'fn main() { println!("{}", (std::env::args().count() as f64 * 1.5).sqrt()); }\n' > "$TMP/control.rs"
rustc --edition 2024 --target "$RUST_TARGET" -O -C target-cpu=pentium4 -C linker=rust-lld \
  -o "$(native_path "$TMP/control")" "$(native_path "$TMP/control.rs")"
control_hits="$("$LLVM_OBJDUMP" -d --no-show-raw-insn "$(native_path "$TMP/control")" | grep -c -E "$FORBIDDEN" || true)"
[ "$control_hits" -gt 0 ] || die "audit control failed: a pentium4 build shows no SSE, the audit is blind"
log "instruction audit passed (0 hits; control build: $control_hits hits)"

# --- 7. Run the binary where the host can execute i586 code ---------------------
# A static i386 binary runs on x86_64 Linux through the kernel's 32-bit
# compat layer; every other host (macOS, Windows, arm64 Linux) cannot, and
# that is not a failure of the bundle. Exit status 126/127 means "the
# kernel refused to start it" (no IA32 emulation), which is reported but
# not fatal; any other failure comes from the program's own checks.
if [ "$(uname -s)/$(uname -m)" = "Linux/x86_64" ]; then
  log "running the i586 binary natively"
  set +e
  output="$("$BIN" 2>&1)"
  status=$?
  set -e
  if [ "$status" -eq 126 ] || [ "$status" -eq 127 ]; then
    log "WARNING: this kernel cannot execute 32-bit binaries; run skipped"
  else
    [ "$status" -eq 0 ] || die "the i586 binary failed (exit $status): $output"
    [ "$output" = "smoke-i586 ok" ] || die "unexpected output: $output"
  fi
else
  log "host cannot execute i586 binaries; run skipped"
fi

log "smoke test passed for $PENTIUM_TOOLCHAIN_VERSION on $HOST"
