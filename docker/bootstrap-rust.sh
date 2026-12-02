#!/usr/bin/env bash
# Install official Rust nightly-capable sysroot (x86_64 or aarch64, glibc 2.17+ ABI)
# and compile Crubit (cc_bindings_from_rs) against it on Rocky Linux 8.10.
set -euxo pipefail

: "${TOOLCHAIN_ROOT:?TOOLCHAIN_ROOT must be set}"
: "${RUST_FINAL_VERSION:?RUST_FINAL_VERSION must be set}"
: "${CRUBIT_SHA512:?CRUBIT_SHA512 must be set}"
: "${CRUBIT_URL:?CRUBIT_URL must be set}"

# shellcheck disable=SC1091
source /opt/rh/gcc-toolset-14/enable

ARCH="$(uname -m)"
RUST_TARGET="${ARCH}-unknown-linux-gnu"
WORK_DIR="/tmp/rust-bootstrap"
mkdir -p "${WORK_DIR}"
cd "${WORK_DIR}"

# --- 1. Install official Rust sysroot (rustc, rust-std, rustc-dev, cargo) ---
for comp in rustc rust-std rustc-dev cargo; do
  tarball="${comp}-${RUST_FINAL_VERSION}-${RUST_TARGET}.tar.xz"
  url="https://static.rust-lang.org/dist/${tarball}"
  curl -fsSL --retry 3 --retry-delay 5 "${url}" -o "${tarball}"
  curl -fsSL --retry 3 --retry-delay 5 "${url}.sha256" -o "${tarball}.sha256"
  sha256sum -c "${tarball}.sha256"
  tar xf "${tarball}"
  bash "${comp}-${RUST_FINAL_VERSION}-${RUST_TARGET}/install.sh" \
    --prefix="${TOOLCHAIN_ROOT}/rust-sysroot" \
    --disable-ldconfig
  rm -rf "${tarball}" "${tarball}.sha256" "${comp}-${RUST_FINAL_VERSION}-${RUST_TARGET}"
done

# Link Rocky 8 rustfmt and libclang into custom sysroot for Chromium bindgen actions
ln -sf /usr/bin/rustfmt "${TOOLCHAIN_ROOT}/rust-sysroot/bin/rustfmt"
mkdir -p "${TOOLCHAIN_ROOT}/rust-sysroot/lib64"
ln -sf /usr/lib64/libclang.so* "${TOOLCHAIN_ROOT}/rust-sysroot/lib64/"

# --- 2. Build Crubit (cc_bindings_from_rs) from verified source ---
curl -fsSL --retry 3 --retry-delay 5 "${CRUBIT_URL}" -o crubit.tar.xz
echo "${CRUBIT_SHA512}  crubit.tar.xz" | sha512sum -c -
mkdir -p crubit-src
tar xf crubit.tar.xz -C crubit-src

pushd crubit-src/crubit
RUSTC="${TOOLCHAIN_ROOT}/rust-sysroot/bin/rustc" \
RUSTC_BOOTSTRAP=1 \
RUSTFLAGS="-Clink-args=-Wl,-z,origin -Clink-args=-Wl,-rpath,\$ORIGIN/../lib" \
  "${TOOLCHAIN_ROOT}/rust-sysroot/bin/cargo" build \
    --offline --locked --release \
    -p cc_bindings_from_rs --bin cc_bindings_from_rs
cp -a target/release/cc_bindings_from_rs "${TOOLCHAIN_ROOT}/crubit/bin/"
popd

cp -a "${TOOLCHAIN_ROOT}/rust-sysroot/lib/"*.so* "${TOOLCHAIN_ROOT}/crubit/lib/"
cp -an "${TOOLCHAIN_ROOT}/rust-sysroot/lib/rustlib/${RUST_TARGET}/lib/"libstd-*.so "${TOOLCHAIN_ROOT}/crubit/lib/"

rm -rf "${WORK_DIR}"
