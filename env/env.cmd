@echo off
rem Activate the Pentium Rust Linux musl toolchain in the current cmd.exe window:
rem     call C:\path\to\the\bundle\env.cmd
rem
rem Same contract as env.sh / env.ps1: rust\bin and tools\bin are prepended
rem to PATH so that a rustup installation cannot shadow the pinned compiler,
rem cargo links i586-unknown-linux-musl with rust-lld (there is no Linux C
rem compiler on Windows), CARGO_HOME is left untouched and the
rem root/version/target are exported.
rem No setlocal on purpose: the variables must survive the end of the script.

rem %~dp0 is the directory of this script with a trailing backslash; strip it
rem so that the variable looks like the one exported by env.sh and env.ps1.
set "PENTIUM_TOOLCHAIN_ROOT=%~dp0"
if "%PENTIUM_TOOLCHAIN_ROOT:~-1%"=="\" set "PENTIUM_TOOLCHAIN_ROOT=%PENTIUM_TOOLCHAIN_ROOT:~0,-1%"
set /p PENTIUM_TOOLCHAIN_VERSION=<"%PENTIUM_TOOLCHAIN_ROOT%\VERSION"
set "PENTIUM_TARGET=i586-unknown-linux-musl"
set "PATH=%PENTIUM_TOOLCHAIN_ROOT%\rust\bin;%PENTIUM_TOOLCHAIN_ROOT%\tools\bin;%PATH%"
rem Cargo reads CARGO_TARGET_<TRIPLE>_LINKER (upper case, dashes to underscores).
set "CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER=rust-lld"
set "RUSTUP_TOOLCHAIN="
