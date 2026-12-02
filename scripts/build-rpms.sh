#!/usr/bin/env bash
# Build chromium, chromium-common, and chromium-headless RPMs for Rocky Linux 8
# (x86_64 or aarch64) inside the Rocky Linux 8 toolchain container.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

VERSION="${CHROMIUM_VERSION_OVERRIDE:-${CHROMIUM_VERSION}}"
if [ "${VERSION}" = "latest" ]; then
  VERSION="$("${REPO_ROOT}/scripts/check-latest-version.sh")"
fi
RELEASE="${CHROMIUM_RELEASE_OVERRIDE:-${CHROMIUM_RELEASE}}"
TARGET_ARCH="${TARGET_ARCH:-$(uname -m)}"
case "${TARGET_ARCH}" in
  x86_64|amd64)
    TARGET_ARCH="x86_64"
    DOCKER_PLATFORM="linux/amd64"
    ;;
  aarch64|arm64)
    TARGET_ARCH="aarch64"
    DOCKER_PLATFORM="linux/arm64"
    ;;
  *)
    echo "Unsupported TARGET_ARCH: ${TARGET_ARCH} (expected x86_64 or aarch64)" >&2
    exit 1
    ;;
esac

TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}"
CACHE_DIR="${SOURCES_CACHE_DIR:-${REPO_ROOT}/sources-cache}"
OUT_DIR="${OUT_DIR:-${REPO_ROOT}/dist}"
WORK_DIR="${BUILD_WORK_DIR:-${REPO_ROOT}/build/rpmbuild-${TARGET_ARCH}}"
CCACHE_DIR="${CCACHE_DIR:-}"
BUILD_SRPM="${CHROMIUM_BUILD_SRPM:-0}"

mem_kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"

# Auto-detect RAM to decide safe CFI/ThinLTO default (>= 32 GB enables CFI)
if [ -z "${CHROMIUM_ENABLE_CFI:-}" ]; then
  if [ "${mem_kb}" -ge 31000000 ]; then
    CHROMIUM_ENABLE_CFI=1
  else
    CHROMIUM_ENABLE_CFI=0
  fi
fi

# Prevent ld.lld OOM kills on <= 24 GB RAM hosts by serializing heavy link steps
if [ -z "${CHROMIUM_CONCURRENT_LINKS:-}" ]; then
  if [ "${mem_kb}" -gt 0 ] && [ "${mem_kb}" -lt 24000000 ]; then
    CHROMIUM_CONCURRENT_LINKS=1
  else
    CHROMIUM_CONCURRENT_LINKS=""
  fi
fi

CHROMIUM_JOBS="${CHROMIUM_JOBS:-$(nproc)}"
RPMBUILD_MODE="-bb"
if [ "${BUILD_SRPM}" = "1" ]; then
  RPMBUILD_MODE="-ba"
fi

USE_CCACHE=0
DOCKER_VOLUMES=(
  -v "${REPO_ROOT}:/src:ro"
  -v "${CACHE_DIR}:/sources-cache:ro"
  -v "${WORK_DIR}:/rpmbuild"
  -v "${OUT_DIR}:/out"
)

if [ -n "${CCACHE_DIR}" ]; then
  mkdir -p "${CCACHE_DIR}"
  DOCKER_VOLUMES+=(-v "${CCACHE_DIR}:/ccache")
  USE_CCACHE=1
fi

mkdir -p "${WORK_DIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "${OUT_DIR}"/{rpms,srpms}

echo "=== Building Chromium ${VERSION}-${RELEASE} for Rocky Linux 8 (${TARGET_ARCH}) ==="
echo "  Platform         : ${DOCKER_PLATFORM}"
echo "  Toolchain image  : ${TOOLCHAIN_IMAGE}"
echo "  Parallel jobs    : ${CHROMIUM_JOBS}"
echo "  Concurrent links : ${CHROMIUM_CONCURRENT_LINKS:-auto}"
echo "  CFI / ThinLTO    : ${CHROMIUM_ENABLE_CFI}"
echo "  Build SRPM       : ${BUILD_SRPM}"
echo "  ccache dir       : ${CCACHE_DIR:-disabled}"
echo "  Output dir       : ${OUT_DIR}"

docker run --rm \
  --platform "${DOCKER_PLATFORM}" \
  --ulimit nofile=4096:65536 \
  "${DOCKER_VOLUMES[@]}" \
  -e "HOST_UID=$(id -u)" \
  -e "HOST_GID=$(id -g)" \
  -e "VERSION=${VERSION}" \
  -e "RELEASE=${RELEASE}" \
  -e "TYPESCRIPT_VERSION=${TYPESCRIPT_VERSION}" \
  -e "TARGET_ARCH=${TARGET_ARCH}" \
  -e "RPMBUILD_MODE=${RPMBUILD_MODE}" \
  -e "CHROMIUM_JOBS=${CHROMIUM_JOBS}" \
  -e "CHROMIUM_ENABLE_CFI=${CHROMIUM_ENABLE_CFI}" \
  -e "CHROMIUM_CONCURRENT_LINKS=${CHROMIUM_CONCURRENT_LINKS}" \
  -e "CHROMIUM_WITH_CHROMEDRIVER=${CHROMIUM_WITH_CHROMEDRIVER:-0}" \
  -e "CHROMIUM_WITH_QT5=${CHROMIUM_WITH_QT5:-0}" \
  -e "CHROMIUM_WITH_DEBUGINFO=${CHROMIUM_WITH_DEBUGINFO:-0}" \
  -e "USE_CCACHE=${USE_CCACHE}" \
  -e "CCACHE_DIR=/ccache" \
  -e "CCACHE_MAXSIZE=${CCACHE_MAXSIZE:-10G}" \
  -e "CCACHE_COMPRESS=1" \
  -e "CCACHE_SLOPPINESS=include_file_mtime,time_macros" \
  -e "CCACHE_BASEDIR=/rpmbuild/BUILD" \
  -e "CCACHE_NOHASHDIR=true" \
  "${TOOLCHAIN_IMAGE}" \
  bash -euxo pipefail -c '
    if [ "${USE_CCACHE}" = "1" ]; then
      ccache --zero-stats || true
    fi

    cp -a /src/rpm/chromium.spec /rpmbuild/SPECS/
    cp -a /src/rpm/sources/* /rpmbuild/SOURCES/
    cp -a /src/rpm/patches/*.patch /rpmbuild/SOURCES/
    ln -sf "/sources-cache/chromium-${VERSION}-linux.tar.xz" /rpmbuild/SOURCES/
    ln -sf "/sources-cache/TypeScript-${TYPESCRIPT_VERSION}.tar.gz" /rpmbuild/SOURCES/
    ln -sf "/sources-cache/TypeScript-${TYPESCRIPT_VERSION}-vendor.tar.gz" /rpmbuild/SOURCES/
    ln -sf "/sources-cache/crubit.tar.xz" /rpmbuild/SOURCES/

    rpmbuild_args=(
      "${RPMBUILD_MODE}" /rpmbuild/SPECS/chromium.spec
      --define "_topdir /rpmbuild"
      --define "chromium_version ${VERSION}"
      --define "chromium_release ${RELEASE}"
      --define "typescript_version ${TYPESCRIPT_VERSION}"
      --define "chromium_jobs ${CHROMIUM_JOBS}"
    )

    if [ "${CHROMIUM_ENABLE_CFI}" = "1" ]; then
      rpmbuild_args+=(--with cfi)
    fi
    if [ -n "${CHROMIUM_CONCURRENT_LINKS}" ]; then
      rpmbuild_args+=(--define "chromium_concurrent_links ${CHROMIUM_CONCURRENT_LINKS}")
    fi
    if [ "${CHROMIUM_WITH_CHROMEDRIVER}" = "1" ]; then
      rpmbuild_args+=(--with chromedriver)
    fi
    if [ "${CHROMIUM_WITH_QT5}" = "1" ]; then
      rpmbuild_args+=(--with qt5)
    fi
    if [ "${CHROMIUM_WITH_DEBUGINFO}" = "1" ]; then
      rpmbuild_args+=(--with debuginfo)
    fi
    if [ "${USE_CCACHE}" = "1" ]; then
      rpmbuild_args+=(--with ccache)
    fi

    rpmbuild "${rpmbuild_args[@]}"

    if [ "${USE_CCACHE}" = "1" ]; then
      ccache --show-stats || true
    fi

    cp -av "/rpmbuild/RPMS/${TARGET_ARCH}/"*.rpm /out/rpms/
    if compgen -G "/rpmbuild/SRPMS/*.src.rpm" >/dev/null; then
      cp -av /rpmbuild/SRPMS/*.src.rpm /out/srpms/
    fi
    chown -R "${HOST_UID}:${HOST_GID}" /out
    if [ "${USE_CCACHE}" = "1" ]; then
      chown -R "${HOST_UID}:${HOST_GID}" /ccache || true
    fi
  '

echo "=== Build complete (${TARGET_ARCH}) ==="
ls -lh "${OUT_DIR}/rpms"
