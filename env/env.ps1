# Activate the Pentium Rust Linux musl toolchain in the current PowerShell session.
# Dot-source it so that the changes stay in your session:
#
#     . C:\tools\pentium-rust-linux-musl-toolchain-X.Y.Z-x86_64-pc-windows-msvc\env.ps1
#
# Same contract as env.sh: rust\bin and tools\bin are prepended to PATH (so a
# rustup installation cannot shadow the pinned compiler), cargo is told to
# link i586-unknown-linux-musl with rust-lld (no Linux C compiler exists on
# Windows), CARGO_HOME is left untouched (the bundle stays read-only) and
# the root/version/target are exported.
# If script execution is blocked, run once:
#     Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
# Note: cargo still needs the MSVC linker (Build Tools for Visual Studio,
# "Desktop development with C++") to link build scripts and proc-macros,
# which run on the Windows host. The i586 binary itself is linked by rust-lld.

$root = $PSScriptRoot
$env:PENTIUM_TOOLCHAIN_ROOT = $root
$env:PENTIUM_TOOLCHAIN_VERSION = (Get-Content -Raw (Join-Path $root 'VERSION')).Trim()
$env:PENTIUM_TARGET = 'i586-unknown-linux-musl'

$rustBin = Join-Path $root 'rust\bin'
$toolsBin = Join-Path $root 'tools\bin'
# Idempotence: only prepend when the directory is not already in PATH.
if (-not (($env:Path -split ';') -contains $rustBin)) {
    $env:Path = "$rustBin;$toolsBin;$env:Path"
}

# Cargo reads CARGO_TARGET_<TRIPLE>_LINKER, triple upper-cased, dashes to
# underscores. rustc locates rust-lld in its own sysroot.
$env:CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER = 'rust-lld'

# See env.sh: avoids confusing rustup diagnostics if a proxy is ever reached.
Remove-Item Env:RUSTUP_TOOLCHAIN -ErrorAction SilentlyContinue
