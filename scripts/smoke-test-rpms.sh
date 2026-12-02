#!/usr/bin/env bash
# Smoke-test built Chromium RPMs in a clean Rocky Linux 8 container (no toolchain, no EPEL).
# Usage: ./scripts/smoke-test-rpms.sh [rpm_dir] [x86_64|aarch64]
set -euo pipefail

RPM_DIR="${1:-dist/rpms}"
RPM_DIR="$(cd "${RPM_DIR}" && pwd)"
TARGET_ARCH="${2:-${TARGET_ARCH:-$(uname -m)}}"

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

echo "=== Smoke-testing Rocky Linux 8 (${TARGET_ARCH}) RPMs in ${RPM_DIR} ==="

docker run --rm \
  --platform "${DOCKER_PLATFORM}" \
  --ulimit nofile=4096:65536 \
  -v "${RPM_DIR}:/rpms:ro" \
  -v "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/configure-rocky8-repos.sh:/configure-rocky8-repos.sh:ro" \
  -e "TARGET_ARCH=${TARGET_ARCH}" \
  rockylinux:8 \
  bash -euxo pipefail -c '
    /configure-rocky8-repos.sh
    echo "--- 1. Verify expected packages exist (${TARGET_ARCH}) ---"
    ls -la /rpms/chromium-[0-9]*.el8."${TARGET_ARCH}".rpm \
           /rpms/chromium-common-*.el8."${TARGET_ARCH}".rpm \
           /rpms/chromium-headless-*.el8."${TARGET_ARCH}".rpm

    echo "--- 2. Check ELF/RPM GLIBC compatibility (must be <= GLIBC_2.28) ---"
    for pkg in /rpms/chromium*.el8."${TARGET_ARCH}".rpm; do
      echo "Checking requires for $(basename "$pkg")..."
      bad_glibc="$(rpm -qp --requires "$pkg" | grep -E "GLIBC_2\.(29|[3-9][0-9])" || true)"
      if [ -n "${bad_glibc}" ]; then
        echo "ERROR: ${pkg} requires glibc newer than Rocky Linux 8 (2.28):" >&2
        echo "${bad_glibc}" >&2
        exit 1
      fi
    done

    echo "--- 3. Clean dnf install on stock Rocky Linux 8 (${TARGET_ARCH}) ---"
    dnf -y localinstall \
      /rpms/chromium-common-*.el8."${TARGET_ARCH}".rpm \
      /rpms/chromium-headless-*.el8."${TARGET_ARCH}".rpm \
      /rpms/chromium-[0-9]*.el8."${TARGET_ARCH}".rpm

    echo "--- 4. Verify headless_shell and chromium-browser execution ---"
    /usr/lib64/chromium-browser/headless_shell --version
    /usr/bin/chromium-browser --version

    echo "--- 5. Verify headless_shell DOM dump ---"
    /usr/lib64/chromium-browser/headless_shell \
      --no-sandbox --disable-gpu --dump-dom \
      "data:text/html,<h1>rocky8-${TARGET_ARCH}-ok</h1>" | grep -q "rocky8-${TARGET_ARCH}-ok"

    echo "=== ALL ROCKY LINUX 8 (${TARGET_ARCH}) SMOKE TESTS PASSED ==="
  '
