#!/usr/bin/env bash
# Harden Rocky Linux 8 DNF configuration against stale community mirrors and
# transient network resets by switching to authoritative dl.rockylinux.org
# baseurls and enabling generous retry/timeout settings.
set -euxo pipefail

# Configure resilient DNF retries and timeouts
cat >> /etc/dnf/dnf.conf <<'EOF'
retries=10
timeout=45
minrate=1000
max_parallel_downloads=10
EOF

# Replace mirrorlist= with authoritative dl.rockylinux.org baseurl= so builds
# never land on an out-of-sync community mirror missing recent AppStream updates
# (such as llvm-toolset 22.x or rust-toolset 1.97.x).
for repo in /etc/yum.repos.d/Rocky-*.repo; do
  [ -f "${repo}" ] || continue
  sed -i \
    -e 's|^mirrorlist=|#mirrorlist=|g' \
    -e 's|^#baseurl=http://dl.rockylinux.org/|baseurl=https://dl.rockylinux.org/|g' \
    -e 's|^baseurl=http://dl.rockylinux.org/|baseurl=https://dl.rockylinux.org/|g' \
    "${repo}"
done
