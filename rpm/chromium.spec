# Chromium RPM spec for Rocky Linux 8 (x86_64)
# Derived from Fedora Project rpms/chromium packaging layout.
# Builds: chromium, chromium-common, chromium-headless
# Optional (%%bcond_with): chromedriver, qt5, cfi, ccache, debuginfo

%bcond_with chromedriver
%bcond_with qt5
%bcond_with cfi
%bcond_with ccache
%bcond_with debuginfo

# Allow CI/scripts to override version/release/toolchain paths via --define
%{!?chromium_version:%global chromium_version 158.0.8127.107}
%{!?chromium_release:%global chromium_release 1}
%{!?typescript_version:%global typescript_version 7.0.2}
%{!?esbuild_version:%global esbuild_version 0.28.2}
%{!?toolchain_root:%global toolchain_root /opt/chromium-toolchain}

# Fix installation issue caused by hard links in locales
%define __os_install_post_hardlink %{nil}
%define _lto_cflags %{nil}
# Multi-threaded XZ binary RPM compression (compatible with stock EL8 rpm 4.14)
%define _binary_payload w2T0.xzdio
%global _default_patch_fuzz 2

%global rust_target %{_arch}-unknown-linux-gnu
%global numjobs %{?chromium_jobs}%{!?chromium_jobs:%{_smp_build_ncpus}}

# Official builds omit DCHECK/debug bloat and compile significantly faster
%global official_build 1

# Rocky Linux 8 has no system libc++; use Chromium's bundled libc++
%global use_custom_libcxx 1

# Rocky Linux 8 ships Python 3.11 in AppStream (matches Fedora EPEL 9)
%global chromium_pybin /usr/bin/python3.11

# Rocky Linux 8 ships GTK 3 (3.22.30); GTK 4 is unavailable on EL8
%global gtk_version 3

# libva (2.13) and PipeWire (0.3.6) on EL8 predate Chromium API requirements
%global use_vaapi 0
%global use_pipewire 0

# Core targets
%global build_headless 1
%global build_chrome_management_service 1
%global build_chromedriver %{with chromedriver}
%global use_qt5 %{with qt5}
%global use_qt6 0

# Bundled libraries on EL8 (mirrors Fedora's %%if 0%%{?rhel} > 8 unbundling guards)
%global bundlere2 1
%global bundlejsoncpp 1
%global bundlewoff2 1
%global bundlelibaom 1
%global bundlelibavif 1
%global bundlesnappy 1
%global bundlezstd 1
%global bundleicu 1
%global bundledav1d 1
%global bundlebrotli 1
%global bundlelibwebp 1
%global bundlecrc32c 1
%global bundleharfbuzz 1
%global bundlelibpng 1
%global bundlelibjpeg 1
%global bundlefreetype 1
%global bundlelibdrm 1
%global bundlefontconfig 1
%global bundleffmpegfree 1
%global bundlehighway 1
%global bundlelibopenjpeg2 1
%global bundlelibtiff 1
%global bundlelibxml 1
%global bundlelibXNVCtrl 1
%global bundlelibsecret 1
%global bundlesimdutf 1
%global bundleminizip 1
%global bundledoubleconversion 1
%global bundlepylibs 1

# System libraries available in Rocky Linux 8 BaseOS / AppStream / PowerTools
%global bundlelibxslt 0
%global bundleflac 0
%global bundlelibusbx 0
%global bundleopus 0
%global bundlelcms2 0

%global chromebuilddir out/Release
%global chromium_menu_name Chromium
%global chromium_path %{_libdir}/chromium-browser

%if ! %{with debuginfo}
%global debug_package %{nil}
%global debug_level 0
%else
%global debug_level 1
%undefine _debugsource_packages
%endif

# Do not generate RPM Provides/Requires for Chromium's private shared libraries
%global __provides_exclude_from ^(%{chromium_path}/.*\\.so|%{chromium_path}/.*\\.so.*)$
%global __requires_exclude ^(%{chromium_path}/.*\\.so|%{chromium_path}/.*\\.so.*)$

# Fancy Ninja build status
%global build_target() \
	export NINJA_STATUS="[%2:%f/%t] " ; \
	ninja -j %{numjobs} %{?chromium_ninja_extra_args} -C '%1' '%2'

Name:           chromium
Version:        %{chromium_version}
Release:        %{chromium_release}%{?dist}
Summary:        An open-source web browser built from source for Rocky Linux 8
License:        BSD-3-Clause AND LGPL-2.1-or-later AND Apache-2.0 AND IJG AND MIT AND GPL-2.0-or-later AND ISC AND OpenSSL AND (MPL-1.1 OR GPL-2.0-only OR LGPL-2.0-only)
URL:            https://www.chromium.org/Home

ExclusiveArch:  x86_64 aarch64

# Upstream Linux source tarball (chromium-linux-tarballs / Chromium official)
Source0:        chromium-%{version}-linux.tar.xz
Source1:        README.rocky8
Source2:        chromium.conf
Source3:        chromium-browser.sh
Source4:        chromium-browser.desktop
Source9:        chromium-browser.xml
Source10:       chromium-browser.appdata.xml
Source11:       master_preferences
Source14:       TypeScript-%{typescript_version}.tar.gz
Source15:       TypeScript-%{typescript_version}-vendor.tar.gz
Source16:       esbuild-%{esbuild_version}.tar.gz
Source17:       esbuild-%{esbuild_version}-vendor.tar.gz
Source22:       crubit.tar.xz

# Curated Fedora x86_64 + EL8 compatibility patches
Patch1:         chromium-115-initial_prefs-etc-path.patch
Patch8:         chromium-117-widevine-other-locations.patch
Patch9:         chromium-154-widevine-no-download.patch
Patch10:        chromium-154-set-extension-content-verification-enforce_strict.patch
Patch20:        chromium-disable-font-tests.patch
Patch21:        chromium-123-screen-ai-service.patch
Patch23:        chromium-build-error-libpng_for_testonly.patch
Patch25:        chromium-153-ftbfs-pipewire-api.patch
Patch26:        chromium-typescript-vendor.patch
Patch31:        chromium-145-disable-enterprise_companion_integration_tests.patch
Patch91:        chromium-108-system-opus.patch
Patch92:        chromium-138-checkversion-nodejs.patch
Patch93:        chromium-csss_style_sheet.patch
Patch94:        chromium-148-v8-sanitize-build-error.patch
Patch96:        chromium-142-crabbyavif-ftbfs-old-rust.patch
Patch141:       chromium-118-dma_buf_export_sync_file-conflict.patch
Patch300:       chromium-145-swiftshader-missing-include.patch
Patch310:       chromium-139-rust-FTBFS-suppress-warnings.patch
Patch311:       chromium-123-fstack-protector-strong.patch
Patch316:       chromium-153-clang++-unknown-argument.patch
Patch318:       memory-allocator-dcheck-assert-fix.patch
Patch319:       chromium-143-swiftshader-llvm-16.0.patch
Patch320:       chromium-149-aarch64-log-error.patch
Patch321:       chromium-151-system-golang.patch
Patch322:       chromium-151-histograms_xml-build-error.patch
Patch354:       chromium-142-split-threshold-for-reg-with-hint.patch
Patch355:       chromium-130-hardware_destructive_interference_size.patch
Patch356:       chromium-141-use_libcxx_modules.patch
Patch357:       chromium-134-type-mismatch-error.patch
Patch358:       chromium-rust-clanglib.patch
Patch359:       chromium-158-el8-aarch64-ifunc.patch
Patch360:       chromium-158-el8-pidfd_open.patch
Patch361:       chromium-158-el8-atk-2.28.patch

# Core Rocky Linux 8.10 toolchains (BaseOS / AppStream / PowerTools)
BuildRequires:  clang >= 19
BuildRequires:  clang-tools-extra
BuildRequires:  compiler-rt
BuildRequires:  gcc-toolset-14-libatomic-devel
BuildRequires:  golang >= 1.21
BuildRequires:  lld >= 19
BuildRequires:  llvm >= 19
BuildRequires:  llvm-devel >= 19
BuildRequires:  nodejs >= 1:22
BuildRequires:  %{chromium_pybin}
BuildRequires:  rustfmt

# System build tools & libraries in Rocky Linux 8.10
BuildRequires:  alsa-lib-devel
BuildRequires:  atk-devel
BuildRequires:  bison
BuildRequires:  bzip2-devel
BuildRequires:  cups-devel
BuildRequires:  dbus-devel
BuildRequires:  dbus-glib-devel
BuildRequires:  desktop-file-utils
BuildRequires:  elfutils
BuildRequires:  elfutils-libelf-devel
BuildRequires:  expat-devel
BuildRequires:  flex
BuildRequires:  fontconfig-devel
BuildRequires:  git-core
BuildRequires:  glib2-devel
BuildRequires:  glibc-devel
BuildRequires:  gperf
BuildRequires:  hwdata
BuildRequires:  kernel-headers
BuildRequires:  libappstream-glib
BuildRequires:  libatomic
BuildRequires:  libcap-devel
BuildRequires:  libcurl-devel
BuildRequires:  libevdev-devel
BuildRequires:  libffi-devel
BuildRequires:  libgcrypt-devel
BuildRequires:  libudev-devel
BuildRequires:  libutempter-devel
BuildRequires:  libuuid-devel
BuildRequires:  libXdamage-devel
BuildRequires:  libXtst-devel
BuildRequires:  libxshmfence-devel
BuildRequires:  mesa-libGL-devel
BuildRequires:  mesa-libgbm-devel
BuildRequires:  nss-devel >= 3.26
BuildRequires:  pam-devel
BuildRequires:  pciutils-devel
BuildRequires:  pkgconfig(atspi-2)
BuildRequires:  pkgconfig(atk-bridge-2.0)
BuildRequires:  pkgconfig(gtk+-3.0)
BuildRequires:  pkgconfig(pangocairo)
BuildRequires:  pkgconfig(x11)
BuildRequires:  pkgconfig(xcb-dri3)
BuildRequires:  pkgconfig(xcb-proto)
BuildRequires:  pkgconfig(xcomposite)
BuildRequires:  pkgconfig(xcursor)
BuildRequires:  pkgconfig(xi)
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(xrandr)
BuildRequires:  pkgconfig(xrender)
BuildRequires:  pkgconfig(xscrnsaver)
BuildRequires:  pkgconfig(xshmfence)
BuildRequires:  pkgconfig(xt)
BuildRequires:  pkgconfig(xtst)
BuildRequires:  pulseaudio-libs-devel
BuildRequires:  speech-dispatcher-devel
BuildRequires:  systemd
BuildRequires:  wayland-devel
BuildRequires:  xcb-proto
BuildRequires:  zlib-devel

%if ! %{bundleflac}
BuildRequires:  flac-devel
%endif
%if ! %{bundlelcms2}
BuildRequires:  lcms2-devel
%endif
%if ! %{bundlelibusbx}
BuildRequires:  libusbx-devel >= 1.0.21
%endif
%if ! %{bundlelibxslt}
BuildRequires:  libxslt-devel
%endif
%if ! %{bundleopus}
BuildRequires:  opus-devel
%endif

%if %{use_qt5}
BuildRequires:  pkgconfig(Qt5Core)
BuildRequires:  pkgconfig(Qt5Widgets)
%endif

# Hardcoded minimum NSS check in crypto/nss_util.cc
Requires:       nss%{_isa} >= 3.26
Requires:       chromium-common%{_isa} = %{version}-%{release}
# Weak dep so stock Rocky 8 machines without EPEL can still install cleanly
Recommends:     nss-mdns%{_isa}

Requires(post): /usr/sbin/semanage
Requires(post): /usr/sbin/restorecon

Provides:       bundled(boringssl)
Provides:       bundled(brotli)
Provides:       bundled(crashpad)
Provides:       bundled(double-conversion)
Provides:       bundled(ffmpeg)
Provides:       bundled(fontconfig)
Provides:       bundled(freetype)
Provides:       bundled(harfbuzz)
Provides:       bundled(highway)
Provides:       bundled(hunspell)
Provides:       bundled(icu)
Provides:       bundled(jsoncpp)
Provides:       bundled(leveldb)
Provides:       bundled(libaom)
Provides:       bundled(libavif)
Provides:       bundled(libdav1d)
Provides:       bundled(libdrm)
Provides:       bundled(libjpeg-turbo)
Provides:       bundled(libpng)
Provides:       bundled(libsecret)
Provides:       bundled(libtiff)
Provides:       bundled(libvpx)
Provides:       bundled(libwebp)
Provides:       bundled(libxml)
Provides:       bundled(libXNVCtrl)
Provides:       bundled(libyuv)
Provides:       bundled(minizip)
Provides:       bundled(openjpeg2)
Provides:       bundled(re2)
Provides:       bundled(simdutf)
Provides:       bundled(skia)
Provides:       bundled(snappy)
Provides:       bundled(sqlite)
Provides:       bundled(v8)
Provides:       bundled(webrtc)
Provides:       bundled(woff2)
Provides:       bundled(zstd)

%description
Chromium is an open-source web browser powered by Blink and V8, compiled from
source for Rocky Linux 8 (x86_64) against native glibc 2.28.

%package common
Summary:        Files needed for both chromium-headless and full Chromium

%description common
Shared libraries, localization packs, ICU data, SwiftShader/Vulkan, ANGLE, and
V8 snapshots required by both chromium and chromium-headless.

%package headless
Summary:        A minimal headless shell built from Chromium
Requires:       chromium-common%{_isa} = %{version}-%{release}

%description headless
A minimal headless client (headless_shell) built from Chromium, suitable for
automation, PDF generation, and CI testing without requiring a desktop display
server.

%if %{build_chromedriver}
%package -n chromedriver
Summary:        WebDriver for Google Chrome/Chromium
Requires:       chromium-common%{_isa} = %{version}-%{release}

%description -n chromedriver
ChromeDriver is a standalone server implementing the W3C WebDriver protocol for
Chromium.
%endif

%if %{use_qt5}
%package qt5-ui
Summary:        Qt5 UI shim for Chromium
Requires:       chromium%{_isa} = %{version}-%{release}

%description qt5-ui
Qt5 UI theme integration library for Chromium.
%endif

%prep
%setup -q -n chromium-%{version}

# Remove precompiled upstream blobs/sysroots so the build uses Rocky 8 headers
# and the pre-bootstrapped Rocky 8 toolchain in %{toolchain_root}.
rm -rf build/linux/debian_bullseye_amd64-sysroot/ \
       build/linux/debian_bullseye_i386-sysroot/ \
       buildtools/linux64/ \
       third_party/node/linux/node-linux-x64/ \
       third_party/node/linux/node-linux-x64.tar.gz \
       third_party/rust-toolchain/ \
       third_party/rust-src/ \
       third_party/devtools-frontend/src/third_party/esbuild/ \
       third_party/ninja/ \
       third_party/openscreen/src/third_party/ninja/ \
       third_party/dawn/third_party/ninja/ \
       third_party/dawn/tools/golang/ \
       third_party/gperf/cipd/ \
       third_party/typescript/linux-amd64/src/lib/tsc \
       buildtools/linux64-format/ \
       buildtools/third_party/eu-strip/bin/eu-strip

# Apply curated Fedora x86_64 + EL8 patches
%patch -P 1 -p1 -b .etc
%patch -P 8 -p1 -b .widevine-other-locations
%patch -P 9 -p1 -b .widevine-no-download
%patch -P 10 -p1 -b .set-extension-content-verification-enforce_strict
%patch -P 20 -p1 -b .disable-font-test
%patch -P 21 -p1 -b .screen-ai-service
%if ! %{bundlelibpng}
%patch -P 23 -p1 -b .build-error-libpng_for_testonly
%endif
%patch -P 25 -p1 -b .ftbfs-pipewire-api
%patch -P 26 -p1 -b .typescript-vendor
%patch -P 31 -p1 -b .disable-enterprise_companion_integration_tests

%if ! %{bundleopus}
%patch -P 91 -p1 -b .system-opus
%endif

%patch -P 92 -p1 -b .nodejs-checkversion
%patch -P 93 -p1 -b .ftbfs-csss_style_sheet
%patch -P 94 -p1 -R -b .v8-sanitize-build-error
%patch -P 96 -p1 -b .crabbyavif-ftbfs-old-rust
%patch -P 141 -p1 -b .dma_buf_export_sync_file-conflict
%patch -P 300 -p1 -b .swiftshader-missing-include
%patch -P 310 -p1 -b .rust-FTBFS-suppress-warnings
%patch -P 311 -p1 -b .fstack-protector-strong
%patch -P 316 -p1 -b .clang++-unknown-argument
%patch -P 318 -p1 -b .memory-allocator-dcheck-assert-fix
%patch -P 319 -p1 -b .swiftshader-llvm-16.0
%patch -P 320 -p1 -b .aarch64-log-error
%patch -P 321 -p1 -b .system-golang
%patch -P 322 -p1 -b .histograms_xml-build-error
%patch -P 354 -p1 -b .split-threshold-for-reg-with-hint
%patch -P 355 -p1 -b .hardware_destructive_interference_size
%patch -P 356 -p1 -b .disable_use_libcxx_modules
%patch -P 357 -p1 -b .type-mismatch-error
%patch -P 358 -p1 -b .rust-clang_lib
%patch -P 359 -p1 -b .el8-aarch64-ifunc
%patch -P 360 -p1 -b .el8-pidfd_open
%patch -P 361 -p1 -b .el8-atk-2.28

# bytemuck 1.25.x selects its portable-SIMD impls with
# #[rustversion::before(2026-01-27)] / since(2026-01-27). rustversion treats every
# stable/beta rustc as older than any nightly date, so the pinned stable Rust
# 1.100.0 sysroot (RUST_FINAL_VERSION in versions.env) takes the legacy branch that
# names core::simd::LaneCount, which that release no longer has (E0425/E0405).
# Gate on the release number instead; revisit if RUST_FINAL_VERSION changes.
bytemuck_src=third_party/rust/chromium_crates_io/vendor/bytemuck-v1/src
test -f "$bytemuck_src/zeroable.rs" -a -f "$bytemuck_src/pod.rs"
if grep -q 'rustversion::\(before\|since\)(2026-01-27)' "$bytemuck_src/zeroable.rs" "$bytemuck_src/pod.rs"; then
    sed -i -e 's/rustversion::before(2026-01-27)/rustversion::before(1.100)/' \
           -e 's/rustversion::since(2026-01-27)/rustversion::since(1.100)/' \
           "$bytemuck_src/zeroable.rs" "$bytemuck_src/pod.rs"
    echo "bytemuck: rewrote rustversion date gates to 1.100"
else
    echo "bytemuck: rustversion date gates already absent; no rewrite"
fi
# Fail now, not hours into ninja, if any date gate survives (e.g. a changed upstream date).
! grep -qE 'rustversion::(before|since)\(20[0-9]{2}-' "$bytemuck_src/zeroable.rs" "$bytemuck_src/pod.rs"

# Normalize Python shebangs to Rocky 8's Python 3.11
find . -type f -iname "*.py" -exec sed -i '1s=^#! */usr/bin/\(python\|env python\)[23]\?=#!%{chromium_pybin}=' {} +

# Branding string in chrome://version
sed -i 's/getenv("CHROME_VERSION_EXTRA")/"Rocky Linux 8"/' chrome/common/channel_info_posix.cc

# Ensure correct platform in User-Agent
sed -i "s/Linux x86_64/Linux %{_arch}/" components/embedder_support/user_agent_utils.cc

# Allow unbundled system libraries with is_official_build=true
sed -i 's/OFFICIAL_BUILD/GOOGLE_CHROME_BUILD/' tools/generate_shim_headers/generate_shim_headers.py

# Wire system Node.js 22
mkdir -p third_party/node/linux/node-linux-x64/bin
ln -fs "$(command -v node)" third_party/node/linux/node-linux-x64/bin/node

# Wire esbuild from pre-bootstrapped toolchain (or PATH)
mkdir -p third_party/devtools-frontend/src/third_party/esbuild
ln -fs "$(PATH=%{toolchain_root}/bin:$PATH command -v esbuild)" \
       third_party/devtools-frontend/src/third_party/esbuild/esbuild

# Wire gn from pre-bootstrapped toolchain (or PATH)
mkdir -p buildtools/linux64
ln -fs "$(PATH=%{toolchain_root}/bin:$PATH command -v gn)" buildtools/linux64/gn

# Wire system gperf
mkdir -p third_party/gperf/cipd/bin
ln -fs "$(command -v gperf)" third_party/gperf/cipd/bin/gperf

# Wire Python 3.11 where Chromium expects bundled cpython3
mkdir -p third_party/cpython3/host/bin
ln -fs %{chromium_pybin} third_party/cpython3/host/bin/python3

%if ! %{bundlelibusbx}
rm -rf third_party/libusb/src
mkdir -p third_party/libusb/src/libusb
ln -fs /usr/include/libusb-1.0/libusb.h third_party/libusb/src/libusb/libusb.h
%endif

# Disable GN strict include checking (mirrors Fedora spec for newer GN)
if ! grep -q "check_includes_strict" build/config/BUILDCONFIG.gn; then
    sed -i '1i # Disable gn strict include checking\ncheck_includes_strict = false\n' build/config/BUILDCONFIG.gn
fi

# Stage pre-bootstrapped Rust 1.100 stable (RUSTC_BOOTSTRAP) sysroot + Crubit binary from toolchain container
# and unpack Crubit's runtime support sources (//build/rust/crubit/BUILD.gn -> support/BUILD.gn).
ln -sf /usr/bin/rustfmt %{toolchain_root}/bin/rustfmt
mkdir -p third_party/rust-toolchain/crubit/bin \
         third_party/rust-toolchain/crubit/lib/third_party
tar xf %{SOURCE22} -C third_party/rust-toolchain/crubit/lib/third_party
cp -a %{toolchain_root}/rust-sysroot/* third_party/rust-toolchain/
cp -a %{toolchain_root}/crubit/bin/cc_bindings_from_rs third_party/rust-toolchain/crubit/bin/
cp -a %{toolchain_root}/crubit/lib/*.so* third_party/rust-toolchain/crubit/lib/

# Ensure GN does not fail if libprofiler_builtins is absent
if ! ls third_party/rust-toolchain/lib/rustlib/%{rust_target}/lib/libprofiler_builtins-*.rlib >/dev/null 2>&1; then
    sed -i '/"profiler_builtins",/d' build/rust/std/BUILD.gn
fi

%build
export PATH="%{toolchain_root}/bin:%{toolchain_root}/rust-sysroot/bin:$PATH"

# Build TypeScript native Go compiler (tsgo) using Rocky 8 Go 1.26 and vendored deps
if [ ! -f .tsgo-built ] || [ ! -x third_party/typescript/linux-amd64/src/lib/tsc ]; then
    rm -rf TypeScript-%{typescript_version}
    tar xf %{SOURCE14}
    tar xf %{SOURCE15} -C TypeScript-%{typescript_version}/tsc
    if [ -f third_party/typescript/linux-amd64/3pp/patches/typescript_native_preview.patch ]; then
        pushd TypeScript-%{typescript_version}/tsc/internal/bundled/libs
        patch -p2 < ../../../../../third_party/typescript/linux-amd64/3pp/patches/typescript_native_preview.patch
        popd
    fi
    pushd TypeScript-%{typescript_version}/tsc
    GOTOOLCHAIN=local go build -mod=vendor -o tsgo ./cmd/tsgo
    popd
    mkdir -p third_party/typescript/linux-amd64/src/lib
    rm -f third_party/typescript/linux-amd64/src/lib/tsc
    cp -a TypeScript-%{typescript_version}/tsc/tsgo third_party/typescript/linux-amd64/src/lib/tsc
    touch .tsgo-built
fi

# Ensure esbuild binary matches the exact version expected by DevTools node_modules/esbuild
req_esbuild="$(%{chromium_pybin} -c 'import json; print(json.load(open("third_party/devtools-frontend/src/node_modules/esbuild/package.json"))["version"])')"
cur_esbuild="$(third_party/devtools-frontend/src/third_party/esbuild/esbuild --version 2>/dev/null || true)"
if [ "${cur_esbuild}" != "${req_esbuild}" ]; then
    rm -rf esbuild-%{esbuild_version}
    tar xf %{SOURCE16}
    tar xf %{SOURCE17} -C esbuild-%{esbuild_version}
    pushd esbuild-%{esbuild_version}
    GOTOOLCHAIN=local go build -mod=vendor -o esbuild ./cmd/esbuild
    popd
    mkdir -p third_party/devtools-frontend/src/third_party/esbuild
    rm -f third_party/devtools-frontend/src/third_party/esbuild/esbuild
    cp -a esbuild-%{esbuild_version}/esbuild third_party/devtools-frontend/src/third_party/esbuild/esbuild
fi

# Compiler and linker flags (override distro GCC flags for Clang)
FLAGS=' -Wno-deprecated-declarations -Wno-unknown-warning-option -Wno-unused-command-line-argument'
FLAGS+=' -Wno-unused-but-set-variable -Wno-unused-result -Wno-unused-function -Wno-unused-variable'
FLAGS+=' -Wno-unused-const-variable -Wno-unneeded-internal-declaration -Wno-unknown-attributes -Wno-unknown-pragmas'
export CFLAGS="$FLAGS"
export CXXFLAGS="$FLAGS"
export LDFLAGS="-Wno-unused-command-line-argument"

export CC=clang
export CXX=clang++
export AR=llvm-ar
export NM=llvm-nm
export RANLIB=llvm-ranlib
export RUSTC="%{toolchain_root}/rust-sysroot/bin/rustc"
export RUSTC_BOOTSTRAP=1

rustc_version="$($RUSTC -V | cut -d' ' -f-2 | sed 's/ /-/')"
rust_bindgen_root="$(dirname "$(dirname "$(command -v bindgen)")")"
rust_sysroot_absolute="$($RUSTC --print sysroot)"

clang_version="$(clang --version | sed -n 's/clang version //p' | cut -d. -f1)"
clang_base_path="$(clang --version | grep InstalledDir | cut -d' ' -f2 | sed 's#/bin##')"

# Core GN defines
CHROMIUM_CORE_GN_DEFINES=""
CHROMIUM_CORE_GN_DEFINES+=' custom_toolchain="//build/toolchain/linux/unbundle:default"'
CHROMIUM_CORE_GN_DEFINES+=' host_toolchain="//build/toolchain/linux/unbundle:default"'
CHROMIUM_CORE_GN_DEFINES+=' is_debug=false dcheck_always_on=false dcheck_is_configurable=false'
CHROMIUM_CORE_GN_DEFINES+=' system_libdir="%{_lib}"'
CHROMIUM_CORE_GN_DEFINES+=' is_official_build=true'
CHROMIUM_CORE_GN_DEFINES+=' chrome_pgo_phase=0'
CHROMIUM_CORE_GN_DEFINES+=' use_custom_libcxx=true'
CHROMIUM_CORE_GN_DEFINES+=' use_sysroot=false'

%if %{with cfi}
CHROMIUM_CORE_GN_DEFINES+=' is_cfi=true use_thin_lto=true'
%else
CHROMIUM_CORE_GN_DEFINES+=' is_cfi=false use_thin_lto=false'
%endif

%if %{with ccache}
CHROMIUM_CORE_GN_DEFINES+=' cc_wrapper="ccache"'
%endif

%if 0%{?chromium_concurrent_links:1}
CHROMIUM_CORE_GN_DEFINES+=' concurrent_links=%{chromium_concurrent_links}'
%endif

CHROMIUM_CORE_GN_DEFINES+=' is_clang=true'
CHROMIUM_CORE_GN_DEFINES+=" clang_base_path=\"$clang_base_path\""
CHROMIUM_CORE_GN_DEFINES+=" clang_version=\"$clang_version\""
CHROMIUM_CORE_GN_DEFINES+=' clang_use_chrome_plugins=false'
CHROMIUM_CORE_GN_DEFINES+=' use_lld=true'

# Rust & Crubit toolchain wiring
CHROMIUM_CORE_GN_DEFINES+=" rust_sysroot_absolute=\"$rust_sysroot_absolute\""
CHROMIUM_CORE_GN_DEFINES+=" rust_bindgen_root=\"$rust_bindgen_root\""
CHROMIUM_CORE_GN_DEFINES+=" rustc_version=\"$rustc_version\""
CHROMIUM_CORE_GN_DEFINES+=' added_rust_stdlib_libs=["addr2line","adler2","gimli","miniz_oxide"]'
CHROMIUM_CORE_GN_DEFINES+=' rust_crubit_root="//third_party/rust-toolchain/crubit/"'

%ifarch aarch64
CHROMIUM_CORE_GN_DEFINES+=' target_cpu="arm64" arm_control_flow_integrity="pac"'
%else
CHROMIUM_CORE_GN_DEFINES+=' target_cpu="x64"'
%endif
CHROMIUM_CORE_GN_DEFINES+=' target_os="linux" current_os="linux"'
CHROMIUM_CORE_GN_DEFINES+=' icu_use_data_file=true'
CHROMIUM_CORE_GN_DEFINES+=' treat_warnings_as_errors=false'
CHROMIUM_CORE_GN_DEFINES+=' enable_iterator_debugging=false'
CHROMIUM_CORE_GN_DEFINES+=' enable_vr=false'
CHROMIUM_CORE_GN_DEFINES+=' build_dawn_tests=false enable_perfetto_unittests=false'
CHROMIUM_CORE_GN_DEFINES+=' disable_fieldtrial_testing_config=true'
CHROMIUM_CORE_GN_DEFINES+=' symbol_level=%{debug_level} blink_symbol_level=0'
CHROMIUM_CORE_GN_DEFINES+=' angle_has_histograms=false'
CHROMIUM_CORE_GN_DEFINES+=' safe_browsing_use_unrar=false'
CHROMIUM_CORE_GN_DEFINES+=' v8_enable_backtrace=true'
CHROMIUM_CORE_GN_DEFINES+=' v8_use_metagen=false'
CHROMIUM_CORE_GN_DEFINES+=' devtools_bundle=false'
export CHROMIUM_CORE_GN_DEFINES

# Browser GN defines (EL8-compatible codecs, GTK3, no VA-API/PipeWire)
CHROMIUM_BROWSER_GN_DEFINES=""
CHROMIUM_BROWSER_GN_DEFINES+=' ffmpeg_branding="Chromium" proprietary_codecs=false is_component_ffmpeg=false enable_ffmpeg_video_decoders=false media_use_ffmpeg=true'
CHROMIUM_BROWSER_GN_DEFINES+=' media_use_openh264=false rtc_use_h264=false'
CHROMIUM_BROWSER_GN_DEFINES+=' use_kerberos=true'
CHROMIUM_BROWSER_GN_DEFINES+=' rtc_video_psnr=false'
CHROMIUM_BROWSER_GN_DEFINES+=' use_gtk=true gtk_version=%{gtk_version}'
CHROMIUM_BROWSER_GN_DEFINES+=' use_gio=true use_pulseaudio=true'
CHROMIUM_BROWSER_GN_DEFINES+=' enable_hangout_services_extension=true'
CHROMIUM_BROWSER_GN_DEFINES+=' enable_remoting=false'
CHROMIUM_BROWSER_GN_DEFINES+=' enable_widevine=true'
CHROMIUM_BROWSER_GN_DEFINES+=' use_vaapi=false'
CHROMIUM_BROWSER_GN_DEFINES+=' rtc_use_pipewire=false rtc_link_pipewire=false'
CHROMIUM_BROWSER_GN_DEFINES+=' use_system_libffi=true'
CHROMIUM_BROWSER_GN_DEFINES+=' use_qt6=false'
%if %{use_qt5}
CHROMIUM_BROWSER_GN_DEFINES+=" use_qt5=true moc_qt5_path=\"$(%{_qt5_qmake} -query QT_HOST_BINS)\""
%else
CHROMIUM_BROWSER_GN_DEFINES+=' use_qt5=false'
%endif
%if ! %{bundlelcms2}
CHROMIUM_BROWSER_GN_DEFINES+=' use_system_lcms2=true'
%endif
export CHROMIUM_BROWSER_GN_DEFINES

# Unbundle the verified Rocky 8 system libraries
system_libs=()
%if ! %{bundlelibusbx}
system_libs+=(libusb)
%endif
%if ! %{bundlelibxslt}
system_libs+=(libxslt)
%endif
%if ! %{bundleopus}
system_libs+=(opus)
%endif
%if ! %{bundleflac}
system_libs+=(flac)
%endif

if [ "${#system_libs[@]}" -gt 0 ]; then
    %{chromium_pybin} build/linux/unbundle/replace_gn_files.py --system-libraries "${system_libs[@]}"
fi

mkdir -p %{chromebuilddir}
cp -a buildtools/linux64/gn %{chromebuilddir}/gn

%{chromebuilddir}/gn --script-executable=%{chromium_pybin} gen \
    --args="$CHROMIUM_CORE_GN_DEFINES $CHROMIUM_BROWSER_GN_DEFINES" \
    %{chromebuilddir}

%if 0%{?chromium_custom_targets:1}
export NINJA_STATUS="[custom:%f/%t] "
ninja -j %{numjobs} %{?chromium_ninja_extra_args} -C '%{chromebuilddir}' %{chromium_custom_targets}
%else
%build_target %{chromebuilddir} chrome
%build_target %{chromebuilddir} chrome_sandbox

%if %{build_headless}
%build_target %{chromebuilddir} headless_shell
%endif

%if %{build_chrome_management_service}
%build_target %{chromebuilddir} chrome_management_service
%endif

%if %{build_chromedriver}
%build_target %{chromebuilddir} chromedriver
%endif
%endif

%install
rm -rf %{buildroot}

mkdir -p %{buildroot}%{_bindir} \
         %{buildroot}%{chromium_path}/locales \
         %{buildroot}%{_sysconfdir}/%{name}/policies/managed \
         %{buildroot}%{_sysconfdir}/%{name}/policies/recommended \
         %{buildroot}%{_mandir}/man1

cp -a %{SOURCE2} %{buildroot}%{_sysconfdir}/%{name}/%{name}.conf
install -m 0755 %{SOURCE3} %{buildroot}%{chromium_path}/chromium-browser.sh

BUILD_TARGET="$(cat /etc/redhat-release)"
sed -i "s|@@BUILD_TARGET@@|$BUILD_TARGET|g" %{buildroot}%{chromium_path}/chromium-browser.sh
sed -i "s|@@EXTRA_FLAGS@@||g" %{buildroot}%{chromium_path}/chromium-browser.sh

ln -s ../..%{chromium_path}/chromium-browser.sh %{buildroot}%{_bindir}/chromium-browser

pushd %{chromebuilddir}
    cp -a icudtl.dat %{buildroot}%{chromium_path}/
    cp -a chrom*.pak resources.pak %{buildroot}%{chromium_path}/
    cp --remove-destination locales/*.pak %{buildroot}%{chromium_path}/locales/
    cp -a MEIPreload/ %{buildroot}%{chromium_path}/

%if %{build_chrome_management_service}
    cp -a chrome_management_service %{buildroot}%{chromium_path}/chrome-management-service
%endif

    cp -a libvk_swiftshader.so %{buildroot}%{chromium_path}/
    cp -a libvulkan.so.1 %{buildroot}%{chromium_path}/
    cp -a vk_swiftshader_icd.json %{buildroot}%{chromium_path}/
    cp -a libEGL.so libGLESv2.so %{buildroot}%{chromium_path}/
    cp -a v8_context_snapshot.bin %{buildroot}%{chromium_path}/

    cp -a chrome %{buildroot}%{chromium_path}/chromium-browser
    cp -a chrome_sandbox %{buildroot}%{chromium_path}/chrome-sandbox
    cp -a chrome_crashpad_handler %{buildroot}%{chromium_path}/chrome_crashpad_handler

    cp -a ../../chrome/app/resources/manpage.1.in %{buildroot}%{_mandir}/man1/chromium-browser.1
    sed -i "s|@@PACKAGE|chromium-browser|g" %{buildroot}%{_mandir}/man1/chromium-browser.1
    sed -i "s|@@MENUNAME|%{chromium_menu_name}|g" %{buildroot}%{_mandir}/man1/chromium-browser.1

%if %{use_qt5}
    cp -a libqt5_shim.so %{buildroot}%{chromium_path}/
%endif

%if %{build_chromedriver}
    cp -a chromedriver %{buildroot}%{chromium_path}/chromedriver
    ln -s ../..%{chromium_path}/chromedriver %{buildroot}%{_bindir}/chromedriver
%endif

%if %{build_headless}
    cp -a headless_shell %{buildroot}%{chromium_path}/
    cp -a headless_*.pak %{buildroot}%{chromium_path}/
%endif
popd

%if ! %{with debuginfo}
pushd %{buildroot}%{chromium_path}/
for f in *.so *.so.1 chrome_crashpad_handler chrome-sandbox chromium-browser headless_shell chromedriver chrome-management-service; do
    [ -f "$f" ] && strip "$f" || :
done
popd
%endif

for size in 256 128 64 48 24; do
    mkdir -p "%{buildroot}%{_datadir}/icons/hicolor/${size}x${size}/apps"
    cp -a "chrome/app/theme/chromium/product_logo_${size}.png" \
          "%{buildroot}%{_datadir}/icons/hicolor/${size}x${size}/apps/chromium-browser.png"
done

install -m 0644 %{SOURCE11} %{buildroot}%{_sysconfdir}/%{name}/master_preferences

mkdir -p %{buildroot}%{_datadir}/applications
desktop-file-install --dir %{buildroot}%{_datadir}/applications %{SOURCE4}

install -D -m 0644 %{SOURCE10} %{buildroot}%{_datadir}/appdata/chromium-browser.appdata.xml
appstream-util validate-relax --nonet %{buildroot}%{_datadir}/appdata/chromium-browser.appdata.xml

mkdir -p %{buildroot}%{_datadir}/gnome-control-center/default-apps
cp -a %{SOURCE9} %{buildroot}%{_datadir}/gnome-control-center/default-apps/

cp -a %{SOURCE1} ./README.rocky8

# Free intermediate object files (~25+ GB) before RPM payload compression
rm -rf %{chromebuilddir}/obj %{chromebuilddir}/thinlto-cache || :

%post
if selinuxenabled; then
    semanage fcontext -a -t bin_t /usr/lib/chromium-browser &>/dev/null || :
    semanage fcontext -a -t bin_t /usr/lib/chromium-browser/chromium-browser.sh &>/dev/null || :
    semanage fcontext -a -t chrome_sandbox_exec_t /usr/lib/chrome-sandbox &>/dev/null || :
    restorecon -R -v %{chromium_path}/chromium-browser &>/dev/null || :
fi

%files
%doc AUTHORS README.rocky8
%license LICENSE
%dir %{_sysconfdir}/%{name}/policies/
%dir %{_sysconfdir}/%{name}/policies/managed/
%dir %{_sysconfdir}/%{name}/policies/recommended/
%dir %{chromium_path}/MEIPreload/
%config(noreplace) %{_sysconfdir}/%{name}/chromium.conf
%config %{_sysconfdir}/%{name}/master_preferences
%{_bindir}/chromium-browser
%{chromium_path}/chrome_*.pak
%{chromium_path}/chrome_crashpad_handler
%{chromium_path}/resources.pak
%{chromium_path}/chromium-browser
%{chromium_path}/chromium-browser.sh
%if %{build_chrome_management_service}
%{chromium_path}/chrome-management-service
%endif
%{chromium_path}/MEIPreload/*
%{chromium_path}/chrome-sandbox
%{_mandir}/man1/chromium-browser.*
%{_datadir}/icons/hicolor/*/apps/chromium-browser.png
%{_datadir}/applications/*.desktop
%{_datadir}/appdata/*.appdata.xml
%{_datadir}/gnome-control-center/default-apps/chromium-browser.xml

%if %{use_qt5}
%files qt5-ui
%{chromium_path}/libqt5_shim.so
%endif

%files common
%{chromium_path}/libvk_swiftshader.so*
%{chromium_path}/libvulkan.so*
%{chromium_path}/vk_swiftshader_icd.json
%{chromium_path}/libEGL.so*
%{chromium_path}/libGLESv2.so*
%{chromium_path}/*.bin
%{chromium_path}/icudtl.dat
%dir %{chromium_path}/
%dir %{chromium_path}/locales/
%lang(af) %{chromium_path}/locales/af*.pak
%lang(am) %{chromium_path}/locales/am*.pak
%lang(ar) %{chromium_path}/locales/ar*.pak
%lang(bg) %{chromium_path}/locales/bg*.pak
%lang(bn) %{chromium_path}/locales/bn*.pak
%lang(ca) %{chromium_path}/locales/ca*.pak
%lang(cs) %{chromium_path}/locales/cs*.pak
%lang(da) %{chromium_path}/locales/da*.pak
%lang(de) %{chromium_path}/locales/de*.pak
%lang(el) %{chromium_path}/locales/el*.pak
%lang(en_GB) %{chromium_path}/locales/en-GB*.pak
# Chromium always requires en-US.pak as fallback (do not tag with %%lang)
%{chromium_path}/locales/en-US*.pak
%lang(es) %{chromium_path}/locales/es*.pak
%lang(et) %{chromium_path}/locales/et*.pak
%lang(fa) %{chromium_path}/locales/fa*.pak
%lang(fi) %{chromium_path}/locales/fi{.pak,_*.pak}
%lang(fil) %{chromium_path}/locales/fil*.pak
%lang(fr) %{chromium_path}/locales/fr*.pak
%lang(gu) %{chromium_path}/locales/gu*.pak
%lang(he) %{chromium_path}/locales/he*.pak
%lang(hi) %{chromium_path}/locales/hi*.pak
%lang(hr) %{chromium_path}/locales/hr*.pak
%lang(hu) %{chromium_path}/locales/hu*.pak
%lang(id) %{chromium_path}/locales/id*.pak
%lang(it) %{chromium_path}/locales/it*.pak
%lang(ja) %{chromium_path}/locales/ja*.pak
%lang(kn) %{chromium_path}/locales/kn*.pak
%lang(ko) %{chromium_path}/locales/ko*.pak
%lang(lt) %{chromium_path}/locales/lt*.pak
%lang(lv) %{chromium_path}/locales/lv*.pak
%lang(ml) %{chromium_path}/locales/ml*.pak
%lang(mr) %{chromium_path}/locales/mr*.pak
%lang(ms) %{chromium_path}/locales/ms*.pak
%lang(nb) %{chromium_path}/locales/nb*.pak
%lang(nl) %{chromium_path}/locales/nl*.pak
%lang(pl) %{chromium_path}/locales/pl*.pak
%lang(pt_BR) %{chromium_path}/locales/pt-BR*.pak
%lang(pt_PT) %{chromium_path}/locales/pt-PT*.pak
%lang(ro) %{chromium_path}/locales/ro*.pak
%lang(ru) %{chromium_path}/locales/ru*.pak
%lang(sk) %{chromium_path}/locales/sk*.pak
%lang(sl) %{chromium_path}/locales/sl*.pak
%lang(sr) %{chromium_path}/locales/sr*.pak
%lang(sv) %{chromium_path}/locales/sv*.pak
%lang(sw) %{chromium_path}/locales/sw*.pak
%lang(ta) %{chromium_path}/locales/ta*.pak
%lang(te) %{chromium_path}/locales/te*.pak
%lang(th) %{chromium_path}/locales/th*.pak
%lang(tr) %{chromium_path}/locales/tr*.pak
%lang(uk) %{chromium_path}/locales/uk*.pak
%lang(ur) %{chromium_path}/locales/ur*.pak
%lang(vi) %{chromium_path}/locales/vi*.pak
%lang(zh_CN) %{chromium_path}/locales/zh-CN*.pak
%lang(zh_TW) %{chromium_path}/locales/zh-TW*.pak

%if %{build_headless}
%files headless
%{chromium_path}/headless_shell
%{chromium_path}/headless_*.pak
%endif

%if %{build_chromedriver}
%files -n chromedriver
%doc AUTHORS
%license LICENSE
%{_bindir}/chromedriver
%{chromium_path}/chromedriver
%endif

%changelog
* Wed Dec 02 2026 chromium-rocky8 maintainers - 158.0.8127.107-1
- Initial Rocky Linux 8 x86_64 packaging modeled on Fedora Project rpms/chromium
- Builds chromium, chromium-common, and chromium-headless against native EL8 glibc 2.28
