#!/usr/bin/env bash
# Bootstrap Stage 2 Rust nightly sysroot (1.97.1 -> 1.98 -> 1.99 -> 1.100 nightly)
# linked against Rocky Linux 8.10's /usr/bin/llvm-config (LLVM 22.1.8)
# and compile Crubit (cc_bindings_from_rs) against that sysroot.
set -euxo pipefail

: "${TOOLCHAIN_ROOT:?TOOLCHAIN_ROOT must be set}"
: "${RUST_HOP1_VERSION:?RUST_HOP1_VERSION must be set}"
: "${RUST_HOP2_VERSION:?RUST_HOP2_VERSION must be set}"
: "${RUST_FINAL_VERSION:?RUST_FINAL_VERSION must be set}"
: "${CRUBIT_SHA512:?CRUBIT_SHA512 must be set}"
: "${CRUBIT_URL:?CRUBIT_URL must be set}"

# shellcheck disable=SC1091
source /opt/rh/gcc-toolset-14/enable

RUST_TARGET="x86_64-unknown-linux-gnu"
WORK_DIR="/tmp/rust-bootstrap"
mkdir -p "${WORK_DIR}"
cd "${WORK_DIR}"

# --- Hop 1: Rocky 8 system rustc (1.97.1) -> 1.98.0 stage 1 ---
curl -fsSL "https://static.rust-lang.org/dist/rustc-${RUST_HOP1_VERSION}-src.tar.xz" -o hop1.tar.xz
tar xf hop1.tar.xz && rm -f hop1.tar.xz

cat > "${WORK_DIR}/bootstrap-hop1.toml" <<EOF
change-id = 999999

[llvm]
download-ci-llvm = false
link-shared = true

[build]
rustc = "/usr/bin/rustc"
cargo = "/usr/bin/cargo"
submodules = false
locked-deps = true
vendor = true
extended = false
tools = []
docs = false
compiler-docs = false
optimized-compiler-builtins = false

[rust]
channel = "stable"
debuginfo-level = 0
deny-warnings = false

[target.${RUST_TARGET}]
llvm-config = "/usr/bin/llvm-config"
EOF

pushd "rustc-${RUST_HOP1_VERSION}-src"
/usr/bin/python3.11 x.py build --stage 1 \
  --config "${WORK_DIR}/bootstrap-hop1.toml" \
  compiler/rustc library
popd

# --- Hop 2: 1.98.0 stage 1 -> 1.99.1 stage 1 + cargo ---
curl -fsSL "https://static.rust-lang.org/dist/rustc-${RUST_HOP2_VERSION}-src.tar.xz" -o hop2.tar.xz
tar xf hop2.tar.xz && rm -f hop2.tar.xz

cat > "${WORK_DIR}/bootstrap-hop2.toml" <<EOF
change-id = 999999

[llvm]
download-ci-llvm = false
link-shared = true

[build]
rustc = "${WORK_DIR}/rustc-${RUST_HOP1_VERSION}-src/build/${RUST_TARGET}/stage1/bin/rustc"
cargo = "/usr/bin/cargo"
submodules = false
locked-deps = true
vendor = true
extended = false
tools = []
docs = false
compiler-docs = false
optimized-compiler-builtins = false

[rust]
channel = "stable"
debuginfo-level = 0
deny-warnings = false

[target.${RUST_TARGET}]
llvm-config = "/usr/bin/llvm-config"
EOF

pushd "rustc-${RUST_HOP2_VERSION}-src"
/usr/bin/python3.11 x.py build --stage 1 --skip-stage0-validation \
  --config "${WORK_DIR}/bootstrap-hop2.toml" \
  compiler/rustc library cargo
cp -f "build/${RUST_TARGET}/stage1-tools-bin/cargo" "build/${RUST_TARGET}/stage1/bin/cargo"
popd
rm -rf "rustc-${RUST_HOP1_VERSION}-src"

# --- Final: 1.99.1 stage 1 -> 1.100.0 stage 2 nightly dist sysroot ---
STAGE0_RUSTC="${WORK_DIR}/rustc-${RUST_HOP2_VERSION}-src/build/${RUST_TARGET}/stage1/bin/rustc"
STAGE0_CARGO="${WORK_DIR}/rustc-${RUST_HOP2_VERSION}-src/build/${RUST_TARGET}/stage1/bin/cargo"

curl -fsSL "https://static.rust-lang.org/dist/rustc-${RUST_FINAL_VERSION}-src.tar.xz" -o final.tar.xz
tar xf final.tar.xz && rm -f final.tar.xz

cat > "${WORK_DIR}/bootstrap-final.toml" <<EOF
change-id = 999999

[llvm]
download-ci-llvm = false
link-shared = true

[build]
rustc = "${STAGE0_RUSTC}"
cargo = "${STAGE0_CARGO}"
submodules = false
locked-deps = true
vendor = true
build-stage = 2
docs = false
compiler-docs = false
extended = false
tools = []
optimized-compiler-builtins = false

[rust]
channel = "nightly"
debuginfo-level = 0
dist-src = false
deny-warnings = false

[target.${RUST_TARGET}]
llvm-config = "/usr/bin/llvm-config"
EOF

pushd "rustc-${RUST_FINAL_VERSION}-src"
/usr/bin/python3.11 x.py dist --stage 2 --skip-stage0-validation \
  --config "${WORK_DIR}/bootstrap-final.toml" \
  rust-std rustc rustc-dev
for tarball in build/dist/*.tar.xz; do
  tar xf "${tarball}" -C build/dist/
done
for installer in build/dist/*/install.sh; do
  bash "${installer}" --prefix="${TOOLCHAIN_ROOT}/rust-sysroot" --disable-ldconfig
done
popd

# Link rustfmt and Rocky 8 libclang into custom sysroot for Chromium bindgen actions
ln -sf /usr/bin/rustfmt "${TOOLCHAIN_ROOT}/rust-sysroot/bin/rustfmt"
mkdir -p "${TOOLCHAIN_ROOT}/rust-sysroot/lib64"
ln -sf /usr/lib64/libclang.so* "${TOOLCHAIN_ROOT}/rust-sysroot/lib64/"

# --- Build Crubit (cc_bindings_from_rs) ---
curl -fsSL "${CRUBIT_URL}" -o crubit.tar.xz
echo "${CRUBIT_SHA512}  crubit.tar.xz" | sha512sum -c -
mkdir -p crubit-src
tar xf crubit.tar.xz -C crubit-src

pushd crubit-src/crubit
RUSTC="${TOOLCHAIN_ROOT}/rust-sysroot/bin/rustc" \
RUSTC_BOOTSTRAP=1 \
RUSTFLAGS="-Clink-args=-Wl,-z,origin -Clink-args=-Wl,-rpath,\$ORIGIN/../lib" \
  "${STAGE0_CARGO}" build --offline --locked --release -p cc_bindings_from_rs --bin cc_bindings_from_rs
cp -a target/release/cc_bindings_from_rs "${TOOLCHAIN_ROOT}/crubit/bin/"
popd

cp -a "${TOOLCHAIN_ROOT}/rust-sysroot/lib/"*.so* "${TOOLCHAIN_ROOT}/crubit/lib/"
cp -an "${TOOLCHAIN_ROOT}/rust-sysroot/lib/rustlib/${RUST_TARGET}/lib/"libstd-*.so "${TOOLCHAIN_ROOT}/crubit/lib/"

rm -rf "${WORK_DIR}"
