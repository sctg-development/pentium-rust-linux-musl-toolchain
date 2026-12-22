# Multi-platform (linux/amd64, linux/arm64) image of the Pentium Rust Linux musl
# toolchain: sctg/pentium-rust-linux-musl-toolchain.
#
# The image is built natively on each architecture by
# sctg-development/build-multi-arch-docker-action (no QEMU), with the very
# same scripts as the host archives, so that "CI in Docker" and "developer
# laptop with the archive" run identical compiler and tool versions.
#
# Note that the image runs on x86_64/arm64 but PRODUCES 32-bit x86 binaries
# (i586-unknown-linux-musl, no SSE): the target is independent of the arch
# the container runs on.
#
# The base image is pinned by digest so that a rebuild of the same commit
# starts from the same Ubuntu 26.04 LTS layers. It is written literally in
# both FROM lines (not through an ARG) because Dependabot only updates
# literal FROM references; keep both digests identical.

# --- Stage 1: build and smoke-test the bundle ---------------------------------
FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS builder

# Build prerequisites: a C linker for the host cargo-binutils build, curl
# (rustup-init), python3 (manifest), xz-utils (archive tools) and git (the
# manifest writer and scripts query it when a .git directory exists).
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl git make python3 xz-utils \
 && rm -rf /var/lib/apt/lists/*

# Version metadata injected by the workflow (the build context has no .git).
ARG BUNDLE_VERSION=0.0.0-dev
ARG GIT_COMMIT=unknown

WORKDIR /src
COPY VERSION LICENSE ./
COPY toolchain/ toolchain/
COPY scripts/ scripts/
COPY env/ env/
COPY docs/bundle-readme.md docs/bundle-readme.md
COPY smoke-test/ smoke-test/

# Same entry points as the host jobs. The scratch directory is removed in the
# same layer so that build caches never reach the image.
RUN GIT_COMMIT="${GIT_COMMIT}" scripts/build-toolchain.sh \
      --prefix /opt/pentium-rust-linux-musl-toolchain \
      --version "${BUNDLE_VERSION}" \
      --work /tmp/toolchain-work \
 && rm -rf /tmp/toolchain-work \
 && scripts/smoke-test.sh /opt/pentium-rust-linux-musl-toolchain

# --- Stage 2: runtime image ----------------------------------------------------
FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd

ARG BUNDLE_VERSION=0.0.0-dev
LABEL org.opencontainers.image.title="Pentium Rust Linux musl toolchain" \
      org.opencontainers.image.description="Pinned Rust for i586-unknown-linux-musl (no SSE/SSE2) with cargo-binutils, to build spotsulf for the legacy gen2/gen3 hardware" \
      org.opencontainers.image.source="https://github.com/sctg-development/pentium-rust-linux-musl-toolchain" \
      org.opencontainers.image.licenses="MIT AND Apache-2.0" \
      org.opencontainers.image.version="${BUNDLE_VERSION}"

# Runtime needs: gcc + libc6-dev because cargo links build scripts and
# proc-macros (compiled for the container's own architecture) with the host
# `cc`; git because spotsulf has git dependencies (analyzer-core);
# ca-certificates for crates.io and GitHub over HTTPS. The i586 binary
# itself is linked by rust-lld and needs none of them.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates gcc git libc6-dev \
 && rm -rf /var/lib/apt/lists/*

COPY --from=builder /opt/pentium-rust-linux-musl-toolchain /opt/pentium-rust-linux-musl-toolchain

# Equivalent of `. env.sh`, which a non-interactive `docker run` would skip.
# The linker variable is what lets `cargo build --target
# i586-unknown-linux-musl` work without any project-side configuration.
ENV PENTIUM_TOOLCHAIN_ROOT=/opt/pentium-rust-linux-musl-toolchain \
    PENTIUM_TOOLCHAIN_VERSION=${BUNDLE_VERSION} \
    PENTIUM_TARGET=i586-unknown-linux-musl \
    CARGO_TARGET_I586_UNKNOWN_LINUX_MUSL_LINKER=rust-lld \
    PATH=/opt/pentium-rust-linux-musl-toolchain/rust/bin:/opt/pentium-rust-linux-musl-toolchain/tools/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

WORKDIR /work
CMD ["bash"]
