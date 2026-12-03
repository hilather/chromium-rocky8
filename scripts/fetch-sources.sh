#!/usr/bin/env bash
# Download and verify Chromium source tarball and TypeScript Go compiler sources
# into sources-cache/ for RPM builds.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

VERSION="${1:-${CHROMIUM_VERSION}}"
if [ "${VERSION}" = "latest" ]; then
  VERSION="$("${REPO_ROOT}/scripts/check-latest-version.sh")"
fi

CACHE_DIR="${SOURCES_CACHE_DIR:-${REPO_ROOT}/sources-cache}"
mkdir -p "${CACHE_DIR}"

TARBALL_NAME="chromium-${VERSION}-linux.tar.xz"
HASHES_NAME="${TARBALL_NAME}.hashes"
BASE_URL="https://github.com/${CHROMIUM_TARBALL_REPO}/releases/download/${VERSION}"

echo "=== Fetching Chromium ${VERSION} source tarball ==="
if [ ! -f "${CACHE_DIR}/${TARBALL_NAME}" ]; then
  curl -fL --retry 5 --retry-delay 5 \
    "${BASE_URL}/${TARBALL_NAME}" \
    -o "${CACHE_DIR}/${TARBALL_NAME}.part"
  mv "${CACHE_DIR}/${TARBALL_NAME}.part" "${CACHE_DIR}/${TARBALL_NAME}"
else
  echo "Using cached ${CACHE_DIR}/${TARBALL_NAME}"
fi

echo "=== Verifying checksum ==="
if curl -fsSL "${BASE_URL}/${HASHES_NAME}" -o "${CACHE_DIR}/${HASHES_NAME}"; then
  expected_sha512="$(awk '/^sha512 / {print $2}' "${CACHE_DIR}/${HASHES_NAME}" | head -n 1 || true)"
  expected_sha256="$(awk '/^sha256 / {print $2}' "${CACHE_DIR}/${HASHES_NAME}" | head -n 1 || true)"
  if [ -n "${expected_sha512}" ]; then
    echo "${expected_sha512}  ${CACHE_DIR}/${TARBALL_NAME}" | sha512sum -c -
  elif [ -n "${expected_sha256}" ]; then
    echo "${expected_sha256}  ${CACHE_DIR}/${TARBALL_NAME}" | sha256sum -c -
  else
    echo "Warning: unrecognized hash format in ${HASHES_NAME}; skipping hash check" >&2
  fi
else
  echo "Warning: ${HASHES_NAME} not found; skipping checksum verification" >&2
fi

TS_TARBALL="TypeScript-${TYPESCRIPT_VERSION}.tar.gz"
TS_VENDOR="TypeScript-${TYPESCRIPT_VERSION}-vendor.tar.gz"

echo "=== Fetching TypeScript ${TYPESCRIPT_VERSION} sources ==="
if [ ! -f "${CACHE_DIR}/${TS_TARBALL}" ]; then
  curl -fL --retry 5 --retry-delay 5 \
    "https://github.com/microsoft/TypeScript/archive/refs/tags/v${TYPESCRIPT_VERSION}.tar.gz" \
    -o "${CACHE_DIR}/${TS_TARBALL}.part"
  mv "${CACHE_DIR}/${TS_TARBALL}.part" "${CACHE_DIR}/${TS_TARBALL}"
else
  echo "Using cached ${CACHE_DIR}/${TS_TARBALL}"
fi

tmp_work="$(mktemp -d)"
trap 'rm -rf "${tmp_work}"' EXIT

if [ ! -f "${CACHE_DIR}/${TS_VENDOR}" ]; then
  echo "=== Creating vendored Go modules archive for TypeScript ${TYPESCRIPT_VERSION} ==="
  tar xf "${CACHE_DIR}/${TS_TARBALL}" -C "${tmp_work}"
  if command -v docker >/dev/null 2>&1 && docker image inspect "${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}" >/dev/null 2>&1; then
    docker run --rm --ulimit nofile=4096:65536 \
      -v "${tmp_work}:/work" \
      -v "${CACHE_DIR}:/cache" \
      -e "HOST_UID=$(id -u)" \
      -e "HOST_GID=$(id -g)" \
      "${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}" \
      bash -euxo pipefail -c "
        cd /work/TypeScript-${TYPESCRIPT_VERSION}/tsc
        GOTOOLCHAIN=local GOPROXY=https://proxy.golang.org go mod vendor
        tar -czf /cache/${TS_VENDOR} vendor
        chown \"\${HOST_UID}:\${HOST_GID}\" /cache/${TS_VENDOR}
        rm -rf /work/TypeScript-${TYPESCRIPT_VERSION}
      "
  elif command -v go >/dev/null 2>&1; then
    (
      cd "${tmp_work}/TypeScript-${TYPESCRIPT_VERSION}/tsc"
      GOPROXY=https://proxy.golang.org go mod vendor
      tar -czf "${CACHE_DIR}/${TS_VENDOR}" vendor
    )
  else
    echo "Error: either docker (with ${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}) or host 'go' is required to vendor TypeScript modules" >&2
    exit 1
  fi
else
  echo "Using cached ${CACHE_DIR}/${TS_VENDOR}"
fi

ESBUILD_TARBALL="esbuild-${ESBUILD_VERSION}.tar.gz"
ESBUILD_VENDOR="esbuild-${ESBUILD_VERSION}-vendor.tar.gz"

echo "=== Fetching esbuild ${ESBUILD_VERSION} sources ==="
if [ ! -f "${CACHE_DIR}/${ESBUILD_TARBALL}" ]; then
  curl -fL --retry 5 --retry-delay 5 \
    "https://github.com/evanw/esbuild/archive/refs/tags/v${ESBUILD_VERSION}.tar.gz" \
    -o "${CACHE_DIR}/${ESBUILD_TARBALL}.part"
  mv "${CACHE_DIR}/${ESBUILD_TARBALL}.part" "${CACHE_DIR}/${ESBUILD_TARBALL}"
else
  echo "Using cached ${CACHE_DIR}/${ESBUILD_TARBALL}"
fi

if [ ! -f "${CACHE_DIR}/${ESBUILD_VENDOR}" ]; then
  echo "=== Creating vendored Go modules archive for esbuild ${ESBUILD_VERSION} ==="
  tar xf "${CACHE_DIR}/${ESBUILD_TARBALL}" -C "${tmp_work}"
  if command -v docker >/dev/null 2>&1 && docker image inspect "${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}" >/dev/null 2>&1; then
    docker run --rm --ulimit nofile=4096:65536 \
      -v "${tmp_work}:/work" \
      -v "${CACHE_DIR}:/cache" \
      -e "HOST_UID=$(id -u)" \
      -e "HOST_GID=$(id -g)" \
      "${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}" \
      bash -euxo pipefail -c "
        cd /work/esbuild-${ESBUILD_VERSION}
        GOTOOLCHAIN=local GOPROXY=https://proxy.golang.org go mod vendor
        tar -czf /cache/${ESBUILD_VENDOR} vendor
        chown \"\${HOST_UID}:\${HOST_GID}\" /cache/${ESBUILD_VENDOR}
        rm -rf /work/esbuild-${ESBUILD_VERSION}
      "
  elif command -v go >/dev/null 2>&1; then
    (
      cd "${tmp_work}/esbuild-${ESBUILD_VERSION}"
      GOPROXY=https://proxy.golang.org go mod vendor
      tar -czf "${CACHE_DIR}/${ESBUILD_VENDOR}" vendor
    )
  else
    echo "Error: either docker (with ${TOOLCHAIN_IMAGE:-chromium-rocky8-toolchain:latest}) or host 'go' is required to vendor esbuild modules" >&2
    exit 1
  fi
else
  echo "Using cached ${CACHE_DIR}/${ESBUILD_VENDOR}"
fi

echo "=== Fetching Crubit runtime support sources ==="
if [ ! -f "${CACHE_DIR}/crubit.tar.xz" ]; then
  curl -fL --retry 5 --retry-delay 5 \
    "${CRUBIT_URL}" \
    -o "${CACHE_DIR}/crubit.tar.xz.part"
  echo "${CRUBIT_SHA512}  ${CACHE_DIR}/crubit.tar.xz.part" | sha512sum -c -
  mv "${CACHE_DIR}/crubit.tar.xz.part" "${CACHE_DIR}/crubit.tar.xz"
else
  echo "${CRUBIT_SHA512}  ${CACHE_DIR}/crubit.tar.xz" | sha512sum -c -
fi

echo "=== Sources ready for Chromium ${VERSION} in ${CACHE_DIR} ==="
ls -lh "${CACHE_DIR}/${TARBALL_NAME}" "${CACHE_DIR}/${TS_TARBALL}" "${CACHE_DIR}/${TS_VENDOR}" "${CACHE_DIR}/${ESBUILD_TARBALL}" "${CACHE_DIR}/${ESBUILD_VENDOR}" "${CACHE_DIR}/crubit.tar.xz"
