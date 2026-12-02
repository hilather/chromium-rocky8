#!/usr/bin/env bash
# Print the latest Chromium Linux Stable version available as a Linux source tarball.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

TARBALL_REPO="${CHROMIUM_TARBALL_REPO:-chromium-linux-tarballs/chromium-tarballs}"

# Primary: chromium-linux-tarballs GitHub release (ensures tarball already exists)
version="$(
  curl -fsSL "https://api.github.com/repos/${TARBALL_REPO}/releases/latest" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin).get("tag_name", "").strip())'
)"

if [ -z "${version}" ]; then
  # Fallback: Chromium Dash Stable Linux API
  version="$(
    curl -fsSL 'https://chromiumdash.appspot.com/fetch_releases?channel=Stable&platform=Linux&num=1' \
      | python3 -c 'import json, sys; data = json.load(sys.stdin); print(data[0]["version"] if data else "")'
  )"
fi

if [ -z "${version}" ]; then
  echo "Error: failed to resolve latest Chromium Linux Stable version" >&2
  exit 1
fi

echo "${version}"
