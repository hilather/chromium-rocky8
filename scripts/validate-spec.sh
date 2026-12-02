#!/usr/bin/env bash
# Validate rpm/chromium.spec, patches, desktop/AppStream metadata, and BuildRequires
# inside a clean rockylinux:8 container.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

docker run --rm \
  --platform linux/amd64 \
  --ulimit nofile=4096:65536 \
  -v "${REPO_ROOT}:/src:ro" \
  -e "CHROMIUM_VERSION=${CHROMIUM_VERSION}" \
  -e "TYPESCRIPT_VERSION=${TYPESCRIPT_VERSION}" \
  rockylinux:8 \
  bash -euxo pipefail -c '
    /src/scripts/configure-rocky8-repos.sh
    dnf -q -y install dnf-plugins-core rpm-build desktop-file-utils libappstream-glib
    dnf config-manager --set-enabled powertools
    dnf -q -y module reset nodejs
    dnf -q -y module enable nodejs:22

    rpmspec --parse /src/rpm/chromium.spec \
      --define "_sourcedir /src/rpm/sources" \
      --define "chromium_version ${CHROMIUM_VERSION}" \
      --define "typescript_version ${TYPESCRIPT_VERSION}" \
      >/tmp/parsed.spec

    echo "=== Binary RPM packages ==="
    rpmspec -q --qf "%{name}-%{version}-%{release}.%{arch}\n" /src/rpm/chromium.spec \
      --define "chromium_version ${CHROMIUM_VERSION}" \
      --define "typescript_version ${TYPESCRIPT_VERSION}"

    echo "=== Checking all Patch files exist ==="
    rpmspec -P /src/rpm/chromium.spec | awk "/^Patch[0-9]+:/ {print \$2}" | while read -r p; do
      test -f "/src/rpm/patches/${p}" || { echo "Missing patch: ${p}" >&2; exit 1; }
    done

    echo "=== Validating desktop & AppStream metadata ==="
    desktop-file-validate /src/rpm/sources/chromium-browser.desktop
    appstream-util validate-relax --nonet /src/rpm/sources/chromium-browser.appdata.xml

    echo "=== Verifying all BuildRequires resolve in Rocky Linux 8.10 ==="
    /usr/libexec/platform-python - <<PYEOF
import os, subprocess, sys, dnf
reqs = subprocess.check_output([
    "rpmspec", "-q", "--buildrequires", "/src/rpm/chromium.spec",
    "--define", "chromium_version " + os.environ["CHROMIUM_VERSION"],
    "--define", "typescript_version " + os.environ["TYPESCRIPT_VERSION"],
], universal_newlines=True).splitlines()
base = dnf.Base()
base.conf.read()
base.conf.substitutions.update_from_etc("/")
base.read_all_repos()
base.fill_sack(load_system_repo=False)
missing = [r for r in reqs if not len(base.sack.query().available().filter(provides=r))]
print("Checked %d BuildRequires: %d resolved, %d missing" % (len(reqs), len(reqs) - len(missing), len(missing)))
for m in missing:
    print("UNRESOLVED BuildRequires:", m, file=sys.stderr)
sys.exit(1 if missing else 0)
PYEOF
  '
