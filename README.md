# chromium-rocky8

Build **`chromium`**, **`chromium-common`**, and **`chromium-headless`** RPM packages from source for **Rocky Linux 8 (`x86_64`)**, following the Fedora Project's `rpms/chromium` packaging layout and CI-driven builds.

See [PLAN.md](PLAN.md) for the full technical architecture, Rocky Linux 8.10 dependency audit, and maintenance strategy.

## Packages Produced

- `chromium-<version>-<release>.el8.x86_64.rpm` — Full graphical Chromium browser
- `chromium-common-<version>-<release>.el8.x86_64.rpm` — Shared assets, locales, ANGLE, SwiftShader/Vulkan, ICU, V8 snapshot
- `chromium-headless-<version>-<release>.el8.x86_64.rpm` — Minimal `headless_shell` binary
- `chromium-<version>-<release>.el8.src.rpm` — Reproducible source RPM

Optional subpackages (`chromedriver`, `qt5-ui`) are supported via `--with chromedriver` / `--with qt5` RPM build flags and disabled by default.

## Quick Start (Local Build via Docker)

> **Requirements:** Docker, `x86_64` Linux host, ≥ 32 GB RAM recommended (16 GB minimum with swap and `CHROMIUM_ENABLE_CFI=0`), ≥ 70 GB free disk space.

### 1. Build the Rocky Linux 8.10 Toolchain Image (once)

```bash
docker build \
  --ulimit nofile=4096:65536 \
  -f docker/Dockerfile.toolchain \
  -t chromium-rocky8-toolchain:latest \
  .
```

### 2. Fetch Upstream Sources

```bash
# Uses CHROMIUM_VERSION from versions.env, or pass "latest"
./scripts/fetch-sources.sh
```

### 3. Build the Rocky Linux 8 x86_64 RPMs

```bash
./scripts/build-rpms.sh
```

Built packages are written to `dist/rpms/` and `dist/srpms/`.

### 4. Smoke-Test in Clean `rockylinux:8`

```bash
./scripts/smoke-test-rpms.sh dist/rpms
```

## CI Configuration (GitHub Actions)

1. **Toolchain image:** Run the **Build Toolchain Image** workflow (`.github/workflows/toolchain.yml`) once to publish `ghcr.io/<owner>/chromium-rocky8-toolchain:latest`.
2. **Runner sizing:** Set the repository variable `BUILD_RUNNER` (Settings → Secrets and variables → Actions → Variables) to a larger runner label (e.g., `ubuntu-latest-16-cores` or `self-hosted`). If unset, `build-chromium.yml` falls back to `ubuntu-latest` with disk cleanup, swap, and low-RAM link settings (`CHROMIUM_ENABLE_CFI=0`).
3. **Chromium build:** Trigger **Build Chromium RPMs (Rocky 8)** manually (`workflow_dispatch`, optionally passing a specific version or `latest`), or let the scheduled check build new Stable releases automatically.

## Syncing Fedora Patches

To pull or refresh the x86_64 compatibility patches from Fedora's `rpms/chromium`:

```bash
./scripts/sync-fedora-patches.sh
```
