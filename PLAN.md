# Chromium for Rocky Linux 8 (x86_64) — Architecture & Build Plan

## 1. Background & Goal

EPEL 8 retired `chromium` in early 2025 (at Chromium 133) because Koji's strict policy of building exclusively against frozen system packages and bootstrapping all toolchains inside every single SRPM build became unsustainable for EL8.

The goal of **`chromium-rocky8`** is to build current upstream Chromium Stable releases from source for **Rocky Linux 8 (`x86_64`)**, following the Fedora Project's `rpms/chromium` packaging layout and producing three installable RPMs:

- **`chromium`** — Full desktop Chromium browser (`/usr/lib64/chromium-browser/chromium-browser`, wrapper `/usr/bin/chromium-browser`, sandbox, crashpad, desktop entry, icons, `/etc/chromium/chromium.conf`, policies dir, SELinux contexts)
- **`chromium-common`** — Shared runtime assets required by both `chromium` and `chromium-headless` (ANGLE `libEGL.so`/`libGLESv2.so`, SwiftShader/Vulkan libs, V8 context snapshot, `icudtl.dat`, locale `.pak` files)
- **`chromium-headless`** — Minimal headless binary (`headless_shell` and `headless_*.pak`) depending on `chromium-common`

> **Out of scope:** YUM/DNF repository hosting, GPG repo metadata, and package distribution infrastructure. CI outputs the `.el8.x86_64.rpm` (and `.src.rpm`) build artifacts directly.

---

## 2. Verified Rocky Linux 8.10 Platform Inventory

Direct inspection of `rockylinux:8` (Rocky Linux 8.10, `glibc 2.28-251.el8_10`) shows that RHEL 8.10 Application Streams still maintain surprisingly modern core toolchains:

| Component | Rocky Linux 8.10 Repo | Version | Strategy |
| :--- | :--- | :--- | :--- |
| `glibc` / target ABI | BaseOS | `2.28` | Compile natively inside `rockylinux:8` with `use_sysroot=false` so all binaries link cleanly against EL8 `glibc 2.28` |
| `clang` / `llvm` / `lld` / `compiler-rt` | AppStream (`llvm-toolset:rhel8`) | `22.1.8` | Use Rocky 8 system LLVM/Clang 22.1.8 directly (same major series as Fedora's EPEL 9 build) |
| `gcc-toolset-14-libatomic-devel` | AppStream | `14.2.1` | Use Rocky 8 system package |
| `golang` | AppStream (`go-toolset:rhel8`) | `1.26.11` | Use Rocky 8 system Go for Dawn, `esbuild`, and TypeScript Go (`tsgo`) |
| `nodejs` | AppStream (`nodejs:22` module) | `22.x` | Enable `nodejs:22` module stream in the builder image |
| `python3.11` | AppStream | `3.11.13` | Use `/usr/bin/python3.11` as `chromium_pybin` (matching Fedora's EPEL 9 spec) |
| `rust` / `cargo` / `rustfmt` | AppStream (`rust-toolset:rhel8`) | `1.97.1` | Bootstrap stage-2 nightly `rustc 1.100.0` + `crubit` + `bindgen-cli` once in the cached toolchain image |
| `ninja-build` | PowerTools | `1.8.2` (too old) | Build `ninja 1.13.2` from source once in the toolchain image |
| `gn` | Not in EL8 base | — | Build `gn` from source once in the toolchain image |
| `esbuild` | Not in EL8 base | — | Build `esbuild` from source with Rocky 8 Go once in the toolchain image |
| `gtk3-devel`, `wayland-devel`, `mesa-libgbm-devel`, `nss-devel` | AppStream / PowerTools | `3.22.30` / `1.21.0` / `23.1.4` / `3.124.0` | Use Rocky 8 system libraries (`gtk_version=3`) |
| `libva-devel`, `pipewire-devel` | AppStream | `2.13.0`, `0.3.6` (too old) | Disable (`use_vaapi=false`, `rtc_use_pipewire=false`), matching Fedora's existing EL8 spec guards |
| C++ stdlib (`libcxx`) | Not in EL8 | — | Use Chromium's bundled libc++ (`use_custom_libcxx=true`), matching Fedora's `%{?rhel}` spec |

---

## 3. Architecture: Two-Layer Containerized RPM Pipeline

To keep every Chromium release build fast, reproducible, and maintainable (avoiding 1.5–2 hours of toolchain compilation on every Chromium release), the project splits cleanly into **two container layers** plus a **Fedora-derived RPM spec**:

```
┌─────────────────────────────────────────────────────────────────────────┐
│ Layer 1: Toolchain Image (docker/Dockerfile.toolchain)                  │
│ Base: rockylinux:8 (BaseOS + AppStream + PowerTools, nodejs:22)         │
│ Installs Rocky 8 system build deps (LLVM/Clang 22, Go 1.26, Py 3.11,    │
│ GCC Toolset 14, GTK3/Wayland/Mesa/NSS/X11/Audio/CUPS/DBus devel)        │
│ Bootstraps once into /opt/chromium-toolchain:                           │
│   • ninja 1.13.2                                                        │
│   • gn (upstream)                                                       │
│   • esbuild (via Rocky 8 Go)                                            │
│   • bindgen-cli (via Rocky 8 Cargo)                                     │
│   • rustc 1.100.0 nightly sysroot (1.97 → 1.98 → 1.99 → 1.100,          │
│     linked against Rocky 8 /usr/bin/llvm-config)                        │
│   • Crubit cc_bindings_from_rs                                          │
│ Cached in GHCR: ghcr.io/<owner>/chromium-rocky8-toolchain:<tag>         │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │
                                     ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ Layer 2: RPM Build Execution (scripts/build-rpms.sh + rpm/chromium.spec)│
│ 1. Resolves latest Chromium Stable version (Chromium Dash / tarballs)   │
│ 2. Fetches & verifies chromium-<ver>-linux.tar.xz + TypeScript 7.x      │
│ 3. Applies curated Fedora x86_64 + EL8 compatibility patches            │
│ 4. Runs rpmbuild -ba inside the Rocky 8 toolchain container:            │
│      • Links /opt/chromium-toolchain tools (Rust, Crubit, Ninja, GN,    │
│        esbuild, bindgen) and builds tsgo                                │
│      • Configures GN with use_sysroot=false, use_custom_libcxx=true,    │
│        is_clang=true, use_lld=true, gtk_version=3, use_vaapi=false,     │
│        rtc_use_pipewire=false, bundled third-party codecs/libs          │
│      • Compiles targets: chrome, chrome_sandbox, headless_shell         │
│      • Packages chromium, chromium-common, chromium-headless (+ SRPM)   │
│ 5. Smoke-tests RPM installation & glibc/SONAME deps in clean rockylinux:8│
└─────────────────────────────────────────────────────────────────────────┘
```

### Key Design Decisions

1. **Pure Rocky Linux 8 Target ABI (`use_sysroot=false`)**
   Upstream Chromium's Debian Bullseye sysroot requires `glibc >= 2.31` and fails on Rocky 8 (`glibc 2.28`). Compiling inside `rockylinux:8` with `use_sysroot=false` and `use_custom_libcxx=true` guarantees every ELF binary links exclusively against Rocky Linux 8's native `glibc 2.28` and system shared libraries.

2. **Bundled Third-Party Libraries on EL8**
   Following Fedora's own `%if 0%{?rhel} > 8` guards in `chromium.spec`, libraries that are too old on EL8 (`icu`, `harfbuzz`, `freetype`, `fontconfig`, `libpng`, `libjpeg`, `libwebp`, `libtiff`, `libopenjpeg2`, `libdrm`, `libxml`, `ffmpeg`, `dav1d`, `libaom`, `libavif`, `brotli`, `zstd`, `re2`, `jsoncpp`, `woff2`, `snappy`, `crc32c`, `highway`, `simdutf`, `minizip`, `libsecret`, `libXNVCtrl`, `double-conversion`, `jinja2`) stay bundled from Chromium's source tree. Stable low-level EL8 libraries (`libffi`, `libxslt`, `flac`, `opus`, `lcms2`, `libusbx`, `zlib`, `nss`, `gtk3`, `dbus`, `cups`, `alsa`, `pulseaudio`, `mesa`, `wayland`, `x11`) use the Rocky 8 system packages.

3. **Zero EPEL Dependency at Runtime**
   In Fedora's spec, `nss-mdns` is a hard `Requires:` (which only exists in EPEL 8 on Rocky 8). Our spec changes it to `Recommends: nss-mdns%{_isa}` so the resulting RPMs install cleanly on a stock Rocky Linux 8 host without requiring EPEL.

4. **Fedora Patch Parity + Automation**
   The x86_64 compatibility patches from `src.fedoraproject.org/rpms/chromium` are vendored under `rpm/patches/` with a `scripts/sync-fedora-patches.sh` helper so bumping to new Chromium milestones stays low-friction and auditable.

5. **Optional Subpackages via `%bcond`**
   - `chromium`, `chromium-common`, `chromium-headless` are always built.
   - `chromedriver` (`--with chromedriver`) and `qt5-ui` (`--with qt5`) are available as opt-in RPM build conditionals (`%bcond_with`), disabled by default to reduce compile time and dependencies.

6. **Docker `ulimit nofile` Workaround**
   Modern Docker daemons pass `RLIMIT_NOFILE=1073741816`, which causes severe slowdowns/hangs in EL8 `rpm`/`dnf`. All local scripts and CI container steps explicitly pass `--ulimit nofile=4096:65536`.

---

## 4. CI/CD Pipeline Design (GitHub Actions)

Three focused workflows in `.github/workflows/`:

1. **`validate.yml`** (on every push / PR)
   - ShellCheck on all `scripts/*.sh`
   - Validates `rpm/chromium.spec` syntax and macro expansion inside `rockylinux:8` via `rpmspec --parse`
   - Verifies all `BuildRequires` resolve in Rocky Linux 8.10 repos
   - Validates `chromium-browser.appdata.xml` and `chromium-browser.desktop`

2. **`toolchain.yml`** (manual dispatch, weekly check, or changes to `docker/Dockerfile.toolchain`)
   - Builds `docker/Dockerfile.toolchain` on `linux/amd64`
   - Pushes the cached Rocky 8.10 builder image to GHCR (`ghcr.io/<owner>/chromium-rocky8-toolchain:latest` and versioned tags)

3. **`build-chromium.yml`** (scheduled check for new Chromium Stable releases + `workflow_dispatch` with optional version override)
   - **Step 1 (`check-version`)**: Queries Chromium Dash / `chromium-linux-tarballs` for the latest Linux Stable version and skips if already built (unless forced).
   - **Step 2 (`build`)**:
     - Runs on configurable runner `${{ vars.BUILD_RUNNER || 'ubuntu-latest' }}` (recommends a 16+ vCPU / 32+ GB RAM GitHub larger runner or self-hosted runner; includes disk cleanup, swap provisioning, and `ccache` support for smaller runners).
     - Pulls `ghcr.io/<owner>/chromium-rocky8-toolchain:latest`.
     - Downloads the Chromium source tarball, verifies SHA-256/SHA-512 hashes, runs `rpmbuild -ba` inside the Rocky 8 container.
     - Smoke-tests `dnf localinstall` of `chromium-common`, `chromium-headless`, and `chromium` in a clean `rockylinux:8` container, verifying `headless_shell --version`, `chromium-browser --version`, and that `rpm -qp --requires` contains no `GLIBC_2.29+` symbols.
     - Uploads `chromium-*.el8.x86_64.rpm`, `chromium-common-*.el8.x86_64.rpm`, `chromium-headless-*.el8.x86_64.rpm`, and `.src.rpm` as GitHub Actions artifacts (with optional GitHub Release attachment when `create_release=true`).

### Hardware & Runner Sizing Guidance

| Runner Profile | RAM | Free Disk | Approx. Clean Build Time | Recommended GN Tuning |
| :--- | :--- | :--- | :--- | :--- |
| Standard `ubuntu-latest` (4 vCPU) | 16 GB (+16 GB swap) | ~65 GB (after cleanup) | ~5–7 h (risk of 6 h timeout without `ccache`) | `is_cfi=false use_thin_lto=false symbol_level=0` |
| GitHub Larger Runner (16 vCPU) or Self-Hosted | 64 GB | 150+ GB | ~45–75 min | `is_cfi=true use_thin_lto=true symbol_level=0` (official-grade) |

The build script exposes `CHROMIUM_ENABLE_CFI` (default `0` on `<= 16 GB` RAM, `1` on `>= 32 GB` RAM) and `CHROMIUM_JOBS` so both resource-constrained and full-size runners work cleanly out of the box.

---

## 5. Repository Layout

```
chromium-rocky8/
├── PLAN.md                              # This architecture & implementation plan
├── README.md                            # Usage, local builds, CI configuration
├── versions.env                         # Pinned toolchain & Chromium versions
├── docker/
│   └── Dockerfile.toolchain             # Rocky 8.10 + LLVM 22 + Rust 1.100 + Crubit + Ninja/GN/esbuild/Node 22
├── rpm/
│   ├── chromium.spec                    # Fedora-derived RPM spec targeting Rocky Linux 8 x86_64
│   ├── sources/                         # Static RPM sources (wrapper, conf, desktop, appdata, prefs, README)
│   └── patches/                         # Curated Fedora x86_64 + EL8 patches (synced via script)
├── scripts/
│   ├── check-latest-version.sh          # Resolves latest Chromium Stable release
│   ├── fetch-sources.sh                 # Downloads & verifies Chromium + TypeScript source tarballs
│   ├── sync-fedora-patches.sh           # Syncs x86_64 patches from src.fedoraproject.org/rpms/chromium
│   ├── build-rpms.sh                    # Runs rpmbuild inside the Rocky 8 toolchain container
│   └── smoke-test-rpms.sh               # Installs built RPMs in clean rockylinux:8 and checks ABI/execution
└── .github/
    └── workflows/
        ├── validate.yml                 # PR/push spec + script + Rocky 8 dep validation
        ├── toolchain.yml                # Builds & publishes cached Rocky 8 toolchain container to GHCR
        └── build-chromium.yml           # Automated & manual latest Chromium RPM build + smoke test
```

---

## 6. Maintenance Playbook (New Chromium Releases)

1. `check-latest-version.sh` detects a new Stable milestone/patch release (e.g., `158.0.8127.107` → `159.x`).
2. For minor security updates within the same milestone: `build-chromium.yml` updates the version dynamically and builds cleanly against the cached toolchain image.
3. For major milestone bumps (~every 4 weeks):
   - Run `./scripts/sync-fedora-patches.sh` to inspect/update patches against Fedora Rawhide / EPEL 9 `rpms/chromium`.
   - Update `versions.env` if Upstream Chromium bumps its required Rust / TypeScript / Ninja version, which triggers `toolchain.yml` to rebuild the cached GHCR toolchain image.
