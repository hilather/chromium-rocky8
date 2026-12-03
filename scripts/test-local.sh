#!/usr/bin/env bash
# Replicate GitHub Actions CI checks and multi-arch Rocky Linux 8 builds locally.
#
# Default mode (fast iterative pre-flight, ~4-8m cold / ~1-3m warm):
#   1. ShellCheck on all repo scripts (via host shellcheck or koalaman/shellcheck:stable)
#   2. RPM spec, patch presence, metadata, and Rocky 8.10 BuildRequires validation
#   3. Source & vendor tarball checksum verification
#   4. x86_64 %prep + tsgo + gn gen + ninja -k 0 smoke targets + Clang syntax sweep
#   5. aarch64 %prep + tsgo + gn gen + ninja -k 0 (QEMU arm64) + native Clang arm64 sweep
#
# Flags:
#   --arch <all|x86_64|aarch64>   Target architecture(s) to test (default: all)
#   --full                        Run full rpmbuild -bb + smoke-test-rpms.sh
#   --reprep                      Force fresh %prep source extraction
#   --skip-lint                   Skip ShellCheck and validate-spec.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

ARCHES="all"
FULL_BUILD="0"
REPREP="0"
SKIP_LINT="0"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --arch)
      ARCHES="${2:?--arch requires all, x86_64, or aarch64}"
      shift 2
      ;;
    --full)
      FULL_BUILD="1"
      shift
      ;;
    --reprep)
      REPREP="1"
      shift
      ;;
    --skip-lint)
      SKIP_LINT="1"
      shift
      ;;
    -h|--help)
      sed -n '2,15p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

VERSION="${CHROMIUM_VERSION_OVERRIDE:-${CHROMIUM_VERSION}}"
TOOLCHAIN_IMAGE_AMD64="${TOOLCHAIN_IMAGE_AMD64:-chromium-rocky8-toolchain:latest}"
TOOLCHAIN_IMAGE_ARM64="${TOOLCHAIN_IMAGE_ARM64:-ghcr.io/hilather/chromium-rocky8-toolchain:latest-arm64}"

DEFAULT_SMOKE_TARGETS="base/allocator/partition_allocator/src/partition_alloc:allocator_core base/logging:log_severity_bindgen chrome_sandbox ui/webui/resources/js:build_ts third_party/devtools-frontend/src/front_end/models/live-metrics/web-vitals-injected:bundled_library"
X86_SMOKE_TARGETS="${X86_SMOKE_TARGETS:-${DEFAULT_SMOKE_TARGETS} obj/base/base/process_posix.o third_party/boringssl:bssl_sys third_party/rust/qr_code/v2:cpp_api_from_rust}"
ARM64_SMOKE_TARGETS="${ARM64_SMOKE_TARGETS:-${DEFAULT_SMOKE_TARGETS}}"

compute_prep_stamp() {
  {
    awk '/^%prep$/,/^%build$/' "${REPO_ROOT}/rpm/chromium.spec"
    LC_ALL=C sha256sum "${REPO_ROOT}"/rpm/patches/*.patch | sed "s|${REPO_ROOT}/|/src/|g"
  } | sha256sum | awk '{print $1}'
}

run_syntax_sweep() {
  local work_dir="$1"
  local target_triple="$2"
  local sysroot_arg="$3"
  local extra_mount=()
  if [ -n "${sysroot_arg}" ]; then
    extra_mount=(-v "${REPO_ROOT}/build/arm64-sysroot:/arm64-sysroot:ro")
  fi

  local sweep_name="chromium-sweep-${target_triple%%-*}"
  docker rm -f "${sweep_name}" >/dev/null 2>&1 || true

  docker run -i --rm \
    --name "${sweep_name}" \
    --platform linux/amd64 \
    --ulimit nofile=4096:65536 \
    -v "${work_dir}:/rpmbuild" \
    "${extra_mount[@]}" \
    -e "VERSION=${VERSION}" \
    -e "TARGET_TRIPLE=${target_triple}" \
    -e "SYSROOT_ARG=${sysroot_arg}" \
    "${TOOLCHAIN_IMAGE_AMD64}" \
    /usr/bin/python3.11 - <<'PYEOF'
import concurrent.futures
import os
import re
import shlex
import subprocess
import sys

build_dir = f"/rpmbuild/BUILD/chromium-{os.environ['VERSION']}/out/Release"
target_triple = os.environ["TARGET_TRIPLE"]
sysroot_arg = os.environ["SYSROOT_ARG"]

cmds_raw = subprocess.check_output(
    ["/opt/chromium-toolchain/bin/ninja", "-C", build_dir, "-t", "commands", "chrome", "chrome_sandbox", "headless_shell"],
    text=True,
    errors="replace",
).splitlines()

# Pre-generate lightweight write_buildflag_header.py headers directly without invoking
# ninja (so cross-container runs never trigger an unwanted gn regeneration).
bf_cmds = []
for line in cmds_raw:
    if "write_buildflag_header.py" in line and "--output " in line:
        toks = shlex.split(line)
        try:
            out_rel = toks[toks.index("--output") + 1]
        except (ValueError, IndexError):
            continue
        if not os.path.exists(os.path.join(build_dir, out_rel)):
            bf_cmds.append(toks)

if bf_cmds:
    print(f"Generating {len(bf_cmds)} buildflag headers ({target_triple})...", flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as ex:
        list(ex.map(lambda c: subprocess.run(c, cwd=build_dir, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False), bf_cmds))

pattern = re.compile(
    r"(arm64|aarch64|neon|sve|tagging|partition_alloc|base/process|base/posix|base/files|sandbox/linux|crashpad|sys_info|dma_buf|ui/gtk|ozone/platform/wayland|ozone/platform/x11|opus|flac|libusb|libxslt)"
)

jobs = []
for line in cmds_raw:
    if ("clang++ " not in line and "clang " not in line) or " -c " not in line:
        continue
    tokens = shlex.split(line)
    while tokens and (tokens[0] == "ccache" or "=" in tokens[0]):
        tokens.pop(0)
    if not tokens or tokens[0] not in ("clang", "clang++"):
        continue
    try:
        c_idx = tokens.index("-c")
        src = tokens[c_idx + 1]
    except (ValueError, IndexError):
        continue
    if not pattern.search(src):
        continue
    if not src.endswith((".c", ".cc", ".cpp", ".S")):
        continue
    src_path = os.path.normpath(os.path.join(build_dir, src))
    if not os.path.exists(src_path):
        continue
    filtered = [tokens[0]]
    skip_next = False
    for tok in tokens[1:]:
        if skip_next:
            skip_next = False
            continue
        if tok in ("-o", "-MF"):
            skip_next = True
            continue
        if tok in ("-MD", "-MMD") or tok.startswith("--target="):
            continue
        if sysroot_arg and tok.startswith(("-fprofile-sample-use", "-flto", "-fwhole-program-vtables", "-fsanitize=cfi")):
            continue
        filtered.append(tok)
    filtered.extend([f"--target={target_triple}", "-fsyntax-only", "-fno-color-diagnostics"])
    if sysroot_arg:
        filtered.append(sysroot_arg)
    jobs.append((src, filtered))

print(f"Syntax-checking {len(jobs)} platform/arch C/C++ translation units ({target_triple})...", flush=True)

real_errors = []
skipped_missing_gen = 0

def check_one(item):
    src, cmd = item
    p = subprocess.run(cmd, cwd=build_dir, capture_output=True, text=True)
    return src, p.returncode, p.stderr

sys_prefixes = (
    "sys/", "linux/", "asm/", "gnu/", "bits/", "arpa/", "netinet/",
    "X11/", "wayland", "gtk/", "gdk/", "glib", "gio/", "nss", "alsa/",
    "pulse/", "opus/", "FLAC/", "libusb", "libxslt/", "gbm", "drm", "EGL/", "GLES"
)

with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as ex:
    for src, rc, err in ex.map(check_one, jobs):
        if rc == 0:
            continue
        m = re.search(r"error: '([^']+)' file not found", err)
        if m:
            hdr = m.group(1)
            if hdr.endswith("-protocol.h") or not hdr.startswith(sys_prefixes):
                if hdr.endswith("-protocol.h") or any(k in hdr for k in (".mojom", ".pb.h", ".gen.h", "buildflags", "grit/", "jni", "_generated", "features.h", "version.h", "config.h")) or not os.path.exists(os.path.normpath(os.path.join(build_dir, "../../", hdr))):
                    skipped_missing_gen += 1
                    continue
        real_errors.append((src, err.strip()))

print(f"Sweep finished ({target_triple}): {len(jobs) - len(real_errors) - skipped_missing_gen} passed, {skipped_missing_gen} skipped (ungenerated build headers), {len(real_errors)} failed.", flush=True)
if real_errors:
    for src, err in real_errors[:25]:
        print(f"\n--- ERROR in {src} ---\n{err}", file=sys.stderr)
    sys.exit(1)
PYEOF
}

if [ "${SKIP_LINT}" != "1" ]; then
  echo "=== [1/5] Running ShellCheck (same as validate.yml) ==="
  if command -v shellcheck >/dev/null 2>&1; then
    (
      cd "${REPO_ROOT}"
      shellcheck -x -P SCRIPTDIR scripts/*.sh docker/bootstrap-rust.sh rpm/sources/chromium-browser.sh
    )
  else
    docker run --rm \
      -v "${REPO_ROOT}:/mnt:ro" \
      -w /mnt \
      koalaman/shellcheck:stable \
      -x -P SCRIPTDIR scripts/*.sh docker/bootstrap-rust.sh rpm/sources/chromium-browser.sh
  fi

  echo "=== [2/5] Validating chromium.spec & Rocky 8 BuildRequires (validate-spec.sh) ==="
  "${REPO_ROOT}/scripts/validate-spec.sh"
fi

echo "=== [3/5] Verifying Chromium & TypeScript sources (fetch-sources.sh) ==="
TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE_AMD64}" "${REPO_ROOT}/scripts/fetch-sources.sh" "${VERSION}"

PREP_STAMP="$(compute_prep_stamp)"

if [ "${ARCHES}" = "all" ] || [ "${ARCHES}" = "x86_64" ]; then
  echo "=== [4/5] Testing Rocky Linux 8 x86_64 build ==="
  X86_WORK="${REPO_ROOT}/build/local-ci-x86_64"
  X86_CCACHE="${REPO_ROOT}/build/ccache-x86_64"

  if [ "${FULL_BUILD}" = "1" ]; then
    TARGET_ARCH="x86_64" \
    TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE_AMD64}" \
    BUILD_WORK_DIR="${X86_WORK}" \
    CCACHE_DIR="${X86_CCACHE}" \
    OUT_DIR="${REPO_ROOT}/dist/x86_64" \
    CHROMIUM_REUSE_PREP="1" \
    CHROMIUM_REPREP="${REPREP}" \
    CHROMIUM_NINJA_EXTRA_ARGS="${CHROMIUM_NINJA_EXTRA_ARGS:--k 20}" \
      "${REPO_ROOT}/scripts/build-rpms.sh"
    "${REPO_ROOT}/scripts/smoke-test-rpms.sh" "${REPO_ROOT}/dist/x86_64/rpms" x86_64
  else
    x86_rc=0
    TARGET_ARCH="x86_64" \
    TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE_AMD64}" \
    BUILD_WORK_DIR="${X86_WORK}" \
    CCACHE_DIR="${X86_CCACHE}" \
    CHROMIUM_SHORT_CIRCUIT="1" \
    CHROMIUM_REPREP="${REPREP}" \
    CHROMIUM_NINJA_EXTRA_ARGS="-k 0" \
    CHROMIUM_CUSTOM_TARGETS="${X86_SMOKE_TARGETS}" \
      "${REPO_ROOT}/scripts/build-rpms.sh" || x86_rc=$?

    if [ ! -f "${X86_WORK}/BUILD/chromium-${VERSION}/out/Release/build.ninja" ]; then
      exit "${x86_rc}"
    fi

    echo "=== [4b/5] Native Clang syntax sweep of x86_64 platform sources ==="
    run_syntax_sweep "${X86_WORK}" "x86_64-redhat-linux-gnu" ""
    if [ "${x86_rc}" -ne 0 ]; then
      exit "${x86_rc}"
    fi
  fi
fi

if [ "${ARCHES}" = "all" ] || [ "${ARCHES}" = "aarch64" ]; then
  echo "=== [5/5] Testing Rocky Linux 8 aarch64 build ==="
  ARM64_WORK="${REPO_ROOT}/build/local-ci-aarch64"
  ARM64_CCACHE="${REPO_ROOT}/build/ccache-aarch64"
  X86_TREE="${REPO_ROOT}/build/local-ci-x86_64/BUILD/chromium-${VERSION}"
  ARM64_TREE="${ARM64_WORK}/BUILD/chromium-${VERSION}"

  mkdir -p "${ARM64_WORK}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}

  old_arm_stamp="$(cat "${ARM64_WORK}/.prep-stamp" 2>/dev/null || true)"
  if { [ "${REPREP}" = "1" ] || [ ! -d "${ARM64_TREE}" ] || [ "${old_arm_stamp}" != "${PREP_STAMP}" ]; } && \
     [ -d "${X86_TREE}" ] && [ "$(cat "${REPO_ROOT}/build/local-ci-x86_64/.prep-stamp" 2>/dev/null || true)" = "${PREP_STAMP}" ]; then
    echo "Seeding aarch64 source tree from verified x86_64 %prep tree (skipping slow QEMU xz unpack)..."
    docker run --rm \
      --platform linux/amd64 \
      -v "${X86_TREE}:/from:ro" \
      -v "${ARM64_WORK}/BUILD:/arm64-build" \
      -e "VERSION=${VERSION}" \
      "${TOOLCHAIN_IMAGE_AMD64}" \
      bash -euxo pipefail -c '
        rm -rf "/arm64-build/chromium-${VERSION}"
        mkdir -p "/arm64-build/chromium-${VERSION}"
        tar -C /from \
          --exclude=./out \
          --exclude=./TypeScript-* \
          --exclude=./third_party/typescript/linux-amd64/src/lib/tsc \
          --exclude=./third_party/rust-toolchain \
          -cf - . | tar -C "/arm64-build/chromium-${VERSION}" -xf -
      '
    docker run --rm \
      --platform linux/arm64 \
      --ulimit nofile=4096:65536 \
      -v "${ARM64_WORK}:/rpmbuild" \
      -v "${REPO_ROOT}/sources-cache:/sources-cache:ro" \
      -e "VERSION=${VERSION}" \
      -e "PREP_STAMP=${PREP_STAMP}" \
      "${TOOLCHAIN_IMAGE_ARM64}" \
      bash -euxo pipefail -c '
        cd "/rpmbuild/BUILD/chromium-${VERSION}"
        sed -i "s/Linux x86_64/Linux aarch64/" components/embedder_support/user_agent_utils.cc
        ln -fs "$(command -v node)" third_party/node/linux/node-linux-x64/bin/node
        ln -fs "/opt/chromium-toolchain/bin/esbuild" third_party/devtools-frontend/src/third_party/esbuild/esbuild
        ln -fs "/opt/chromium-toolchain/bin/gn" buildtools/linux64/gn
        mkdir -p third_party/rust-toolchain/crubit/bin third_party/rust-toolchain/crubit/lib/third_party
        tar xf /sources-cache/crubit.tar.xz -C third_party/rust-toolchain/crubit/lib/third_party
        cp -a /opt/chromium-toolchain/rust-sysroot/* third_party/rust-toolchain/
        cp -a /opt/chromium-toolchain/crubit/bin/cc_bindings_from_rs third_party/rust-toolchain/crubit/bin/
        cp -a /opt/chromium-toolchain/crubit/lib/*.so* third_party/rust-toolchain/crubit/lib/
        if ! ls third_party/rust-toolchain/lib/rustlib/aarch64-unknown-linux-gnu/lib/libprofiler_builtins-*.rlib >/dev/null 2>&1; then
          sed -i "/\"profiler_builtins\",/d" build/rust/std/BUILD.gn
        fi
        echo "${PREP_STAMP}" > /rpmbuild/.prep-stamp
      '
  fi

  # Cross-compile tsgo for linux/arm64 on native amd64 Go (~4s) to avoid QEMU Go scheduler stalls
  if [ -d "${ARM64_TREE}" ] && { [ ! -f "${ARM64_TREE}/.tsgo-built" ] || [ ! -x "${ARM64_TREE}/third_party/typescript/linux-amd64/src/lib/tsc" ]; }; then
    echo "Cross-compiling TypeScript Go compiler (tsgo) for linux/arm64 on native amd64..."
    docker run --rm \
      --platform linux/amd64 \
      -v "${ARM64_TREE}:/tree" \
      -v "${REPO_ROOT}/sources-cache:/sources-cache:ro" \
      -e "TYPESCRIPT_VERSION=${TYPESCRIPT_VERSION}" \
      "${TOOLCHAIN_IMAGE_AMD64}" \
      bash -euxo pipefail -c '
        cd /tree
        rm -rf "TypeScript-${TYPESCRIPT_VERSION}"
        tar xf "/sources-cache/TypeScript-${TYPESCRIPT_VERSION}.tar.gz"
        tar xf "/sources-cache/TypeScript-${TYPESCRIPT_VERSION}-vendor.tar.gz" -C "TypeScript-${TYPESCRIPT_VERSION}/tsc"
        if [ -f third_party/typescript/linux-amd64/3pp/patches/typescript_native_preview.patch ]; then
          pushd "TypeScript-${TYPESCRIPT_VERSION}/tsc/internal/bundled/libs"
          patch -p2 < ../../../../../third_party/typescript/linux-amd64/3pp/patches/typescript_native_preview.patch
          popd
        fi
        pushd "TypeScript-${TYPESCRIPT_VERSION}/tsc"
        GOOS=linux GOARCH=arm64 CGO_ENABLED=0 GOTOOLCHAIN=local go build -mod=vendor -o tsgo ./cmd/tsgo
        popd
        mkdir -p third_party/typescript/linux-amd64/src/lib
        cp -a "TypeScript-${TYPESCRIPT_VERSION}/tsc/tsgo" third_party/typescript/linux-amd64/src/lib/tsc
        touch .tsgo-built
        rm -rf "TypeScript-${TYPESCRIPT_VERSION}"
      '
  fi

  # Cross-compile esbuild for linux/arm64 on native amd64 Go (~2s) to avoid QEMU Go stalls
  if [ -d "${ARM64_TREE}" ]; then
    docker run --rm \
      --platform linux/amd64 \
      -v "${ARM64_TREE}:/tree" \
      -v "${REPO_ROOT}/sources-cache:/sources-cache:ro" \
      -e "ESBUILD_VERSION=${ESBUILD_VERSION}" \
      "${TOOLCHAIN_IMAGE_AMD64}" \
      bash -euxo pipefail -c '
        cd /tree
        rm -rf "esbuild-${ESBUILD_VERSION}"
        tar xf "/sources-cache/esbuild-${ESBUILD_VERSION}.tar.gz"
        tar xf "/sources-cache/esbuild-${ESBUILD_VERSION}-vendor.tar.gz" -C "esbuild-${ESBUILD_VERSION}"
        pushd "esbuild-${ESBUILD_VERSION}"
        GOOS=linux GOARCH=arm64 CGO_ENABLED=0 GOTOOLCHAIN=local go build -mod=vendor -o esbuild ./cmd/esbuild
        popd
        mkdir -p third_party/devtools-frontend/src/third_party/esbuild
        rm -f third_party/devtools-frontend/src/third_party/esbuild/esbuild
        cp -a "esbuild-${ESBUILD_VERSION}/esbuild" third_party/devtools-frontend/src/third_party/esbuild/esbuild
        rm -rf "esbuild-${ESBUILD_VERSION}"
      '
  fi

  # Verify all staged build-tool ELF binaries in the aarch64 tree are EM_AARCH64 (183)
  # so host binfmt_misc on x86_64 never masks an Exec format error that would fail on arm64 CI.
  if [ -d "${ARM64_TREE}" ]; then
    docker run -i --rm \
      --platform linux/amd64 \
      -v "${ARM64_TREE}:/tree:ro" \
      "${TOOLCHAIN_IMAGE_AMD64}" \
      /usr/bin/python3.11 - <<'PYEOF'
import os, sys

tools = [
    "/tree/third_party/typescript/linux-amd64/src/lib/tsc",
    "/tree/third_party/devtools-frontend/src/third_party/esbuild/esbuild",
    "/tree/third_party/rust-toolchain/bin/rustc",
    "/tree/third_party/rust-toolchain/crubit/bin/cc_bindings_from_rs",
]
for p in tools:
    if not os.path.exists(p):
        continue
    with open(p, "rb") as f:
        hdr = f.read(20)
    mach = int.from_bytes(hdr[18:20], "little") if hdr[:4] == b"\x7fELF" else -1
    if mach != 183:
        print(f"ERROR: {p} is not an aarch64 ELF binary (e_machine={mach})", file=sys.stderr)
        sys.exit(1)
print("Verified all staged aarch64 build tools are native EM_AARCH64 ELF binaries.")
PYEOF
  fi

  if [ "${FULL_BUILD}" = "1" ]; then
    TARGET_ARCH="aarch64" \
    TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE_ARM64}" \
    BUILD_WORK_DIR="${ARM64_WORK}" \
    CCACHE_DIR="${ARM64_CCACHE}" \
    OUT_DIR="${REPO_ROOT}/dist/aarch64" \
    CHROMIUM_NINJA_EXTRA_ARGS="-k 0" \
      "${REPO_ROOT}/scripts/build-rpms.sh"
    "${REPO_ROOT}/scripts/smoke-test-rpms.sh" "${REPO_ROOT}/dist/aarch64/rpms" aarch64
  else
    arm_rc=0
    TARGET_ARCH="aarch64" \
    TOOLCHAIN_IMAGE="${TOOLCHAIN_IMAGE_ARM64}" \
    BUILD_WORK_DIR="${ARM64_WORK}" \
    CCACHE_DIR="${ARM64_CCACHE}" \
    CHROMIUM_SHORT_CIRCUIT="1" \
    CHROMIUM_REPREP="0" \
    CHROMIUM_NINJA_EXTRA_ARGS="-k 0" \
    CHROMIUM_CUSTOM_TARGETS="${ARM64_SMOKE_TARGETS}" \
      "${REPO_ROOT}/scripts/build-rpms.sh" || arm_rc=$?

    if [ ! -f "${ARM64_TREE}/out/Release/build.ninja" ]; then
      exit "${arm_rc}"
    fi

    echo "=== [5b/5] Native x86_64 Clang cross-syntax sweep of aarch64 platform sources ==="
    ARM64_SYSROOT="${REPO_ROOT}/build/arm64-sysroot"
    if [ ! -d "${ARM64_SYSROOT}/usr/include/gnu" ]; then
      mkdir -p "${ARM64_SYSROOT}"
      cid="$(docker create --platform linux/arm64 "${TOOLCHAIN_IMAGE_ARM64}")"
      docker cp "${cid}:/usr/include" "${ARM64_SYSROOT}/include-tmp"
      docker rm -f "${cid}" >/dev/null
      mkdir -p "${ARM64_SYSROOT}/usr"
      rm -rf "${ARM64_SYSROOT}/usr/include"
      mv "${ARM64_SYSROOT}/include-tmp" "${ARM64_SYSROOT}/usr/include"
    fi

    run_syntax_sweep "${ARM64_WORK}" "aarch64-redhat-linux-gnu" "--sysroot=/arm64-sysroot"
    if [ "${arm_rc}" -ne 0 ]; then
      echo "ERROR: aarch64 target build failed with exit code ${arm_rc}" >&2
      exit "${arm_rc}"
    fi
  fi
fi

echo "=== ALL LOCAL CI CHECKS PASSED (${ARCHES}) ==="
