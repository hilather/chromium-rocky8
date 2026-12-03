#!/usr/bin/env bash
# Print the latest Chromium Linux Stable version available as a Linux source tarball.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

TARBALL_REPO="${CHROMIUM_TARBALL_REPO:-chromium-linux-tarballs/chromium-tarballs}"

auth_args=()
api_token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -n "${api_token}" ]; then
  auth_args=(-H "Authorization: Bearer ${api_token}")
fi

# Primary: chromium-linux-tarballs GitHub release (ensures tarball already exists)
version=""
if resp="$(curl -fsSL "${auth_args[@]}" "https://api.github.com/repos/${TARBALL_REPO}/releases/latest" 2>/dev/null)"; then
  version="$(printf '%s' "${resp}" | python3 -c 'import json, sys; print(json.load(sys.stdin).get("tag_name", "").strip())' 2>/dev/null || true)"
fi

if [ -z "${version}" ]; then
  # Fallback: Chromium Dash Stable Linux API
  if resp="$(curl -fsSL 'https://chromiumdash.appspot.com/fetch_releases?channel=Stable&platform=Linux&num=1' 2>/dev/null)"; then
    version="$(printf '%s' "${resp}" | python3 -c 'import json, sys; data = json.load(sys.stdin); print(data[0]["version"] if data else "")' 2>/dev/null || true)"
  fi
fi

if [ -z "${version}" ]; then
  echo "Error: failed to resolve latest Chromium Linux Stable version" >&2
  exit 1
fi

echo "${version}"
