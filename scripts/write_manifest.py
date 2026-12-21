#!/usr/bin/env python3
"""Write MANIFEST.json and SHA256SUMS into a freshly built toolchain bundle.

The manifest answers, for an auditor holding only the archive: which exact
component versions are inside, where each one came from, and which sha256
digest each source had when it was fetched. SHA256SUMS then covers every
file of the bundle so that a damaged or tampered extraction can be detected
with ``sha256sum -c SHA256SUMS`` (or ``shasum -a 256 -c`` on macOS).

Only the standard library is used (Python >= 3.11 for ``tomllib``) so that
the script runs unchanged on every CI host and in the Docker build stage.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import sys
import tomllib
from pathlib import Path

# Files written by this script are excluded from SHA256SUMS: SHA256SUMS can
# not contain its own digest, and MANIFEST.json is listed explicitly instead.
SUMS_NAME = "SHA256SUMS"
MANIFEST_NAME = "MANIFEST.json"


def sha256_file(path: Path) -> str:
    """Return the hex sha256 of *path*, read in 1 MiB chunks.

    Chunked reading keeps memory flat for the 100+ MB LLVM shared libraries
    of the Rust toolchain.
    """
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_env_file(path: Path) -> dict[str, str]:
    """Parse toolchain/versions.env (strict ``KEY=value`` lines, # comments).

    The format is intentionally restricted so that this parser and Bash's
    ``source`` always agree on the values.
    """
    values: dict[str, str] = {}
    # Blank lines and full-line comments are the only non-assignment lines
    # allowed; anything else is reported instead of being silently skipped,
    # because a skipped pin would simply vanish from the manifest.
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        if not sep:
            raise ValueError(f"{path}: malformed line {raw!r}")
        values[key] = value
    return values


def rust_section(bundle: Path) -> dict:
    """Describe the Rust toolchain from rustup's own bookkeeping files.

    rustup leaves two files in the sysroot: ``multirust-channel-manifest.toml``
    (the signed channel manifest it verified downloads against, with the
    sha256 of every component archive) and ``components`` (the components it
    actually installed, as ``<pkg>-<target>`` or bare ``<pkg>`` for
    target-independent ones such as rust-src). Crossing both gives the exact
    list of installed archives with their upstream digests.
    """
    rustlib = bundle / "rust" / "lib" / "rustlib"
    channel_path = rustlib / "multirust-channel-manifest.toml"
    channel = tomllib.loads(channel_path.read_text(encoding="utf-8"))
    installed = set((rustlib / "components").read_text(encoding="utf-8").split())

    # The channel manifest lists every package for every target of the
    # release (thousands of entries); only the installed ones are kept.
    # Packages marked unavailable for a target have no archive to hash.
    components = []
    for pkg_name, pkg in sorted(channel.get("pkg", {}).items()):
        for target, info in sorted(pkg.get("target", {}).items()):
            # rust-src is published for target "*" and recorded without suffix.
            key = pkg_name if target == "*" else f"{pkg_name}-{target}"
            if key not in installed or not info.get("available", False):
                continue
            components.append(
                {
                    "name": pkg_name,
                    "target": target,
                    # rustup prefers the .xz archive when it is published;
                    # the gzip fields are the fallback for older channels.
                    "url": info.get("xz_url") or info.get("url"),
                    "sha256": info.get("xz_hash") or info.get("hash"),
                }
            )

    return {
        "version": channel["pkg"]["rust"]["version"],
        "channel_date": channel.get("date"),
        "channel_manifest_sha256": sha256_file(channel_path),
        "components": components,
    }


def find_crate_archive(cache: Path, name: str, version: str) -> Path | None:
    """Locate ``<name>-<version>.crate`` in cargo's registry cache.

    Cargo verified this file against the crates.io index checksum when it
    downloaded it, so its sha256 is the crates.io checksum of the release.
    """
    # The cache has one sub-directory per registry (named after the index
    # URL hash), hence the wildcard; crates.io is the only registry used.
    for candidate in cache.glob(f"*/{name}-{version}.crate"):
        return candidate
    return None


def cargo_tools(bundle: Path, cache: Path, pins: dict[str, str]) -> list[dict]:
    """Describe every crate installed by ``cargo install`` into tools/.

    ``tools/.crates2.json`` is cargo's install ledger; it maps each package
    id to the binaries it produced, which avoids hard-coding the
    list of cargo-* wrappers that cargo-binutils ships.
    """
    ledger = json.loads((bundle / "tools" / ".crates2.json").read_text(encoding="utf-8"))
    # cargo records binary names with their .exe suffix on Windows in most
    # versions but not all; detect the platform from the bundle itself so
    # that both spellings resolve to the real file.
    exe = ".exe" if (bundle / "tools" / "bin" / "cargo-objdump.exe").exists() else ""
    tools = []
    for package_id, entry in sorted(ledger.get("installs", {}).items()):
        # Package id format: "<name> <version> (<source>)".
        name, version, source = package_id.split(" ", 2)
        crate = find_crate_archive(cache, name, version)
        binaries = []
        for binary in sorted(entry.get("bins", [])):
            path = bundle / "tools" / "bin" / binary
            if not path.exists() and exe and not binary.endswith(exe):
                path = path.with_name(binary + exe)
            binaries.append(
                {"path": path.relative_to(bundle).as_posix(), "sha256": sha256_file(path)}
            )
        tools.append(
            {
                "name": name,
                "version": version,
                "source": source.strip("()"),
                "crate_sha256": sha256_file(crate) if crate else None,
                "locked": True,
                "binaries": binaries,
            }
        )
    # Cross-check the ledger against the pins: a stale tools/ directory or a
    # cargo resolution surprise must fail the build, not ship silently.
    expected = {"cargo-binutils": pins["CARGO_BINUTILS_VERSION"]}
    found = {tool["name"]: tool["version"] for tool in tools}
    if found != expected:
        raise SystemExit(f"installed crates {found} do not match pins {expected}")
    return tools


def build_info(args: argparse.Namespace) -> dict:
    """Collect provenance hints about the build itself.

    SOURCE_DATE_EPOCH is honoured so that a rebuild of the same commit can
    produce the same manifest; otherwise the current UTC time is used.
    """
    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    when = (
        _dt.datetime.fromtimestamp(int(epoch), _dt.timezone.utc)
        if epoch
        else _dt.datetime.now(_dt.timezone.utc)
    )
    info = {
        "git_commit": args.git_commit,
        "date": when.replace(microsecond=0).isoformat(),
    }
    server, repo, run = (
        os.environ.get("GITHUB_SERVER_URL"),
        os.environ.get("GITHUB_REPOSITORY"),
        os.environ.get("GITHUB_RUN_ID"),
    )
    if server and repo and run:
        info["ci_run"] = f"{server}/{repo}/actions/runs/{run}"
    return info


def write_sums(bundle: Path) -> int:
    """Write SHA256SUMS in the ``sha256sum`` text format; return file count.

    Paths are relative and use forward slashes so that the file verifies
    with ``sha256sum -c`` from the bundle root on every OS.
    """
    # Sorted traversal gives a stable file order, so two builds of the same
    # inputs produce diff-able SHA256SUMS files. Symlinks are skipped: the
    # Windows zip cannot represent them and the toolchain does not need them.
    lines = []
    for path in sorted(p for p in bundle.rglob("*") if p.is_file() and not p.is_symlink()):
        rel = path.relative_to(bundle).as_posix()
        if rel == SUMS_NAME:
            continue
        lines.append(f"{sha256_file(path)}  {rel}\n")
    (bundle / SUMS_NAME).write_text("".join(lines), encoding="utf-8", newline="\n")
    return len(lines)


def main() -> int:
    """Entry point: parse arguments, write MANIFEST.json then SHA256SUMS."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--bundle", required=True, type=Path)
    parser.add_argument("--host", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--git-commit", default="unknown")
    parser.add_argument("--crate-cache", required=True, type=Path)
    parser.add_argument(
        "--versions-env",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "toolchain" / "versions.env",
    )
    args = parser.parse_args()

    # resolve() makes relative_to() reliable even when the caller passes a
    # path containing symlinks (e.g. /tmp -> /private/tmp on macOS).
    bundle = args.bundle.resolve()
    pins = read_env_file(args.versions_env)
    rust = rust_section(bundle)
    # Fail early if rustup handed us something else than the pinned release.
    if not rust["version"].startswith(pins["RUST_VERSION"] + " "):
        raise SystemExit(f"Rust {rust['version']} does not match pin {pins['RUST_VERSION']}")

    # Key order is kept stable on purpose (dicts preserve insertion order):
    # humans read this file, and a stable order keeps diffs between releases
    # small and meaningful.
    manifest = {
        "name": "pentium-rust-linux-musl-toolchain",
        # Describes what the bundle is for, so that an auditor holding only
        # the archive knows which CPU baseline the shipped std was built for.
        "target": {"rust_target": pins["RUST_TARGET"], "cpu_baseline": "pentium (i586)",
                   "forbidden_instructions": "SSE, SSE2, CMOV"},
        "version": args.version,
        "host": args.host,
        "build": build_info(args),
        "rustup_init": {
            "version": pins["RUSTUP_VERSION"],
            "sha256": pins.get("RUSTUP_INIT_SHA256_" + args.host.replace("-", "_")),
        },
        "rust": rust,
        "tools": cargo_tools(bundle, args.crate_cache, pins),
    }
    (bundle / MANIFEST_NAME).write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n"
    )
    count = write_sums(bundle)
    print(f"wrote {MANIFEST_NAME} and {SUMS_NAME} ({count} files)", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
