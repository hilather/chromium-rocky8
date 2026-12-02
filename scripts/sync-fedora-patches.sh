#!/usr/bin/env bash
# Synchronize curated x86_64 + EL8 patches and desktop metadata from Fedora's rpms/chromium.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

FEDORA_BRANCH="${1:-${FEDORA_BRANCH:-rawhide}}"
BASE_URL="https://src.fedoraproject.org/rpms/chromium/raw/${FEDORA_BRANCH}/f"
PATCH_DIR="${REPO_ROOT}/rpm/patches"
SOURCE_DIR="${REPO_ROOT}/rpm/sources"

mkdir -p "${PATCH_DIR}" "${SOURCE_DIR}"

PATCHES=(
  "chromium-115-initial_prefs-etc-path.patch"
  "chromium-117-widevine-other-locations.patch"
  "chromium-154-widevine-no-download.patch"
  "chromium-154-set-extension-content-verification-enforce_strict.patch"
  "chromium-disable-font-tests.patch"
  "chromium-123-screen-ai-service.patch"
  "chromium-build-error-libpng_for_testonly.patch"
  "chromium-153-ftbfs-pipewire-api.patch"
  "chromium-typescript-vendor.patch"
  "chromium-145-disable-enterprise_companion_integration_tests.patch"
  "chromium-108-system-opus.patch"
  "chromium-138-checkversion-nodejs.patch"
  "chromium-csss_style_sheet.patch"
  "chromium-148-v8-sanitize-build-error.patch"
  "chromium-142-crabbyavif-ftbfs-old-rust.patch"
  "chromium-118-dma_buf_export_sync_file-conflict.patch"
  "chromium-145-swiftshader-missing-include.patch"
  "chromium-139-rust-FTBFS-suppress-warnings.patch"
  "chromium-123-fstack-protector-strong.patch"
  "chromium-153-clang++-unknown-argument.patch"
  "memory-allocator-dcheck-assert-fix.patch"
  "chromium-143-swiftshader-llvm-16.0.patch"
  "chromium-149-aarch64-log-error.patch"
  "chromium-151-system-golang.patch"
  "chromium-151-histograms_xml-build-error.patch"
  "chromium-142-split-threshold-for-reg-with-hint.patch"
  "chromium-130-hardware_destructive_interference_size.patch"
  "chromium-141-use_libcxx_modules.patch"
  "chromium-134-type-mismatch-error.patch"
  "chromium-rust-clanglib.patch"
)

echo "Syncing ${#PATCHES[@]} patches from Fedora rpms/chromium (${FEDORA_BRANCH})..."
for p in "${PATCHES[@]}"; do
  curl -fsSL "${BASE_URL}/${p}" -o "${PATCH_DIR}/${p}"
  echo "  [ok] ${p}"
done

echo "Syncing chromium-browser.desktop..."
curl -fsSL "${BASE_URL}/chromium-browser.desktop" -o "${SOURCE_DIR}/chromium-browser.desktop"

echo "Done. Patches synced to ${PATCH_DIR}."
