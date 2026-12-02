#!/usr/bin/env bash
# Smoke-test built Chromium RPMs in a clean Rocky Linux 8 container (no toolchain, no EPEL).
# Verifies:
#   1. No GLIBC_2.29+ symbol dependencies exist in any built RPM.
#   2. chromium-common, chromium-headless, and chromium install cleanly via dnf.
#   3. headless_shell and chromium-browser execute and report versions cleanly.
set -euo pipefail

RPM_DIR="${1:-dist/rpms}"
RPM_DIR="$(cd "${RPM_DIR}" && pwd)"

echo "=== Smoke-testing Rocky Linux 8 RPMs in ${RPM_DIR} ==="

docker run --rm \
  --platform linux/amd64 \
  --ulimit nofile=4096:65536 \
  -v "${RPM_DIR}:/rpms:ro" \
  rockylinux:8 \
  bash -euxo pipefail -c '
    echo "--- 1. Verify expected packages exist ---"
    ls -la /rpms/chromium-[0-9]*.el8.x86_64.rpm \
           /rpms/chromium-common-*.el8.x86_64.rpm \
           /rpms/chromium-headless-*.el8.x86_64.rpm

    echo "--- 2. Check ELF/RPM GLIBC compatibility (must be <= GLIBC_2.28) ---"
    for pkg in /rpms/chromium*.el8.x86_64.rpm; do
      echo "Checking requires for $(basename "$pkg")..."
      bad_glibc="$(rpm -qp --requires "$pkg" | grep -E "GLIBC_2\.(29|[3-9][0-9])" || true)"
      if [ -n "${bad_glibc}" ]; then
        echo "ERROR: ${pkg} requires glibc newer than Rocky Linux 8 (2.28):" >&2
        echo "${bad_glibc}" >&2
        exit 1
      fi
    done

    echo "--- 3. Clean dnf install on stock Rocky Linux 8 ---"
    dnf -y localinstall \
      /rpms/chromium-common-*.el8.x86_64.rpm \
      /rpms/chromium-headless-*.el8.x86_64.rpm \
      /rpms/chromium-[0-9]*.el8.x86_64.rpm

    echo "--- 4. Verify headless_shell and chromium-browser execution ---"
    /usr/lib64/chromium-browser/headless_shell --version
    /usr/bin/chromium-browser --version

    echo "--- 5. Verify headless_shell DOM dump ---"
    /usr/lib64/chromium-browser/headless_shell \
      --no-sandbox --disable-gpu --dump-dom \
      "data:text/html,<h1>rocky8-ok</h1>" | grep -q "rocky8-ok"

    echo "=== ALL ROCKY LINUX 8 SMOKE TESTS PASSED ==="
  '
