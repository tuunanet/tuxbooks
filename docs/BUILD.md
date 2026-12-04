# Build and dev environment

The renderer is a plain Vite build of `frontend/`; the Electron main and
preload processes are bundled by `scripts/build-electron.mjs` (esbuild,
CJS, `electron` external); the sidecar is a plain Rust binary from the
`sidecar/` crate — no `custom-protocol` feature, no `frontend/dist`
embed, no Tauri context macro. `cargo build`/`test`/`clippy` run without
any frontend precondition.

## Commands

- `just dev` — Vite dev server (port 1420, hot reload) + debug sidecar +
  the Electron shell pointed at `VITE_DEV_SERVER_URL`. Dev runs use their
  own profile under `.build/dev/` (`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, and
  `XDG_CACHE_HOME`), so they start while an installed ExoShelf is running
  instead of losing the single-instance lock and quitting, and the two
  never share a database. Delete `.build/dev/` to reset the dev library,
  settings, and caches. A stale dev server still holding port 1420 is
  reclaimed when the holder is this project's Vite; anything else on the
  port is reported and left running. `fetch-pdfium` runs first, so PDF
  covers work on a fresh checkout instead of failing the probe. On hosts
  that restrict unprivileged user namespaces, run `just setup-sandbox`
  first (see "Electron runtime binary" below).
- `just setup-sandbox` — give Electron's SUID sandbox helper the
  root-owned setuid mode `just dev` needs on those hosts, once per
  checkout. Needs sudo; idempotent.
- `just build` — renderer bundle, Electron main/preload bundles, release
  sidecar binary built against the pinned glibc floor
  (`just sidecar-release`; needs docker or podman; see "Release sidecar
  ABI floor" below). `fetch-pdfium` runs first so packaging has the library.
- `just build-debug` — same, with the debug sidecar (what E2E runs against).
- `just package [targets]` — electron-builder (`electron-builder.yml`)
  over the `just build` artifacts; default targets deb + pacman + AppImage,
  output in `dist-packages/`. The pacman target needs `bsdtar` and `zstd`
  (`libarchive-tools` and `zstd` on Debian/Ubuntu); the deb target is
  self-contained; the AppImage target needs `objcopy` (`binutils`) and
  `zsyncmake` (`zsync`) to embed AppImageUpdate information and write the
  `.AppImage.zsync` asset (docs/RELEASE.md "AppImage specifics"). The
  Flatpak target (`just package Flatpak`) is separate: it rebuilds the app
  from source inside the flatpak sandbox and exports a single-file bundle
  (below), so it consumes no `just build` artifacts.
- `just check-deb` — the deb packaging gate (below).
- `just check-pacman` — the Arch packaging gate: `.PKGINFO` metadata and
  dependencies, payload, glibc floor, desktop entry, icons (below).
- `just check-pacman-arch` — resolves the Arch package's dependency
  transaction in a current `archlinux` container, so a dependency Arch has
  removed fails here instead of on a user's system. Needs docker or podman.
- `just check-appimage` — the AppImage packaging gate: static runtime,
  payload, AppStream metainfo, a self-mount probe when the host can mount,
  and a boot probe of the image on a scratch profile (docs/RELEASE.md
  "AppImage specifics").
- `just check-flatpak` — the Flatpak packaging gate: installs the bundle
  into a throwaway flatpak user installation and boot-probes it under Xvfb
  on a scratch library (docs/RELEASE.md "Flatpak specifics"). Needs
  `flatpak` and `xvfb`.
- `just check-flatpak-manifest` — the Flatpak manifest gate: the manifest
  parses with the real builder, pins `package.json`'s version, and the
  source generators are byte-identical across two runs at the pinned
  commit. This is the slice CI runs on pull requests; the heavy
  flatpak-builder build itself is release-only.
- `just audit` — the dependency audits (issue #89): the npm audit gate plus
  RustSec `cargo audit` over the sidecar and fuzz lockfiles. Networked.
  The same gates run in CI (.github/workflows/audit.yml, with a weekly
  sweep); triage policy and the current triage table: docs/SUPPLY_CHAIN.md.
- `just check-supply-chain` — the offline supply-chain gate: maturity
  floor, build-script allowlists, audit/SBOM workflow wiring, pinned fuzz
  toolchain. Runs as part of `just check`.
- `just sbom` — writes the CycloneDX SBOM
  (`dist-packages/SBOM-exoshelf-<version>.cdx.json`) over the npm and Rust
  trees; releases publish it (docs/RELEASE.md).

## Electron runtime binary

Since electron 44, the npm package publishes no `postinstall` script, so
`pnpm install` no longer downloads the platform runtime binary on its own
(the old `install.js` postinstall is now the explicit `install-electron`
bin). The root `package.json` wires a `postinstall` hook that runs
`node node_modules/electron/install.js` to restore that behavior — it is
idempotent (exits early when `dist/` already matches the installed
version) and is what fresh clones, CI checkouts, and `just dev`/`just
test-e2e` rely on. If pnpm ever reports a missing
`node_modules/electron/dist`, run the hook manually:
`pnpm exec install-electron`.

That unpacked `dist/` also ships Chromium's SUID sandbox helper, which
`vp install` leaves at mode 755. On hosts that restrict unprivileged user
namespaces (Ubuntu 23.10+ sets
`kernel.apparmor_restrict_unprivileged_userns = 1`), Electron has no other
sandbox to fall back to, and `just dev` aborts with "The SUID sandbox
helper binary was found, but is not configured correctly". Fix it once per
checkout with `just setup-sandbox`, which runs:

    sudo chown root:root "$(node -p 'path.dirname(require("electron")) + "/chrome-sandbox"')"
    sudo chmod 4755 "$(node -p 'path.dirname(require("electron")) + "/chrome-sandbox"')"

`chown` clears the setuid bit, so `chmod` must come last. The E2E
fixtures pass `--no-sandbox`, so `just test-e2e` does not need this; only
`just dev` and manual `pnpm exec electron .` runs do.

## Electron bundles

`scripts/build-electron.mjs` produces `electron/dist/main.cjs` and
`electron/dist/preload.cjs`. `package.json`'s `main` points at the main
bundle; asset paths in main resolve relative to its own `__dirname`
(`frontend/dist` for the renderer, `resources/sidecar` for the packaged
sidecar).

## Release sidecar ABI floor (glibc 2.35)

The release sidecar and document worker are built by `just sidecar-release`
inside a digest-pinned `ubuntu:22.04` container
(`scripts/sidecar-build.Dockerfile`), not on the host. Building on a newer
glibc is a silent, breaking change: Rust's weak `pidfd_spawnp`/`pidfd_getpid`
references bind to the host's versioned symbols, and on the ubuntu-24.04 CI
runner that records a hard `GLIBC_2.39` requirement. The packaged app then
dies the moment it starts the sidecar on Ubuntu 22.04 / Debian 12 with
`version 'GLIBC_2.39' not found`. Against glibc 2.35 those references stay
unversioned, so the binary's floor is 2.34.

`just build` (and therefore `just package`) goes through the container, so
docker or podman is required for packaging. `EXOSHELF_SIDECAR_HOST_BUILD=1`
forces a host build for a quick local check (not portable).
`scripts/check-glibc-floor.sh` (called by `check-deb.sh` and
`check-pacman.sh`) enforces the 2.35 ceiling on the packaged binaries and
fails the build when either needs newer symbols. To raise or lower the floor,
bump the base image digest deliberately and re-run the packaging gate.

## Packaging (electron-builder)

`electron-builder.yml` is the packaging source of truth; the version in
the root `package.json` is the released version. Releases build x64 only,
and the deb, pacman and AppImage artifact names encode that architecture.
Layout in every bundle:

- `app.asar`: `electron/dist/**` + `frontend/dist/**` + `package.json`.
- `resources/sidecar/exoshelf`: the release sidecar binary (kept outside
  the asar — it is a real process), with `libpdfium.so` next to it; the
  sidecar probes the executable's directory for PDFium
  (`sidecar/src/lib.rs pdfium_library_dirs`).
- `resources/sidecar/exoshelf-worker`: the sandboxed document worker
  (ADR 0001). It is built by the same `cargo build` as the sidecar (a
  second `[[bin]]` in the `sidecar/` crate) and located at runtime via the
  `EXOSHELF_WORKER` override or next to the sidecar binary
  (`worker::client::locate`).
- Linux installs to `/opt/exoshelf`, with the desktop entry at
  `usr/share/applications/exoshelf.desktop` and hicolor icons from
  `build/icons/` (regenerate from `scripts/icon-source.png`, see
  brand/README.md).

`scripts/check-deb.sh` is the deb packaging regression gate: it verifies the
built deb's control metadata (package name, exact version match,
non-empty description, **no webkit dependency**), the extracted payload
(Electron binary + executable sidecar + PDFium resource), the desktop
entry (structure plus `desktop-file-validate` when installed), and
hicolor icons. `scripts/check-pacman.sh` covers the Arch package: `.PKGINFO`
metadata and resolvable dependencies, the same payload and glibc floor, the
desktop entry, and the icons (docs/RELEASE.md "Pacman specifics").
`scripts/check-pacman-arch.sh` resolves that package's transaction inside a
current `archlinux` container, which catches a dependency Arch has removed
(docker or podman required). `scripts/check-appimage.sh` covers the AppImage:
static type2-runtime (no host `libfuse2`), payload, and a self-mount probe
(docs/RELEASE.md "AppImage specifics"). Run `just check-deb`,
`just check-pacman`, `just check-pacman-arch` and `just check-appimage` after
`just package`; CI's build job runs all three targets and gates on every
packaging-relevant push, and the release workflow gates the published
artifacts.

### Snap packaging

The Snap Store build is `snap/snapcraft.yaml`, hand-authored and deliberately
not electron-builder's snap target; docs/adr/0020-snap-classic-confinement.md
records the reasoning. It declares `base: bare` + `build-base: core24`,
`confinement: classic`, `grade: stable`, x64 only, and packages
electron-builder's `dist-packages/linux-unpacked` tree, the same Electron
binary, `app.asar` and `resources/sidecar/` bits the deb, pacman and AppImage
ship. `chrome-sandbox` ships root:root 4755 so Chromium's renderer sandbox
works under classic (snap squashfs mounts are not nosuid), which is why the
packaged app starts without `--no-sandbox`; this is the packaged counterpart
of the `just setup-sandbox` fix in "Electron runtime binary" above. There is
no XDG rewriting and no command-chain wrapper.

Three recipes wrap the flow:

- `just snap` packs `exoshelf_<version>_amd64.snap` from the linux-unpacked
  output.
- `just check-snap` is the payload/metadata gate; the snap is a squashfs
  image, so it reads it with `unsquashfs` (`squashfs-tools` must be
  installed).
- `just snap-install` sideloads the snap with `sudo snap install --dangerous
  --classic` and runs the boot probe; run it yourself, since it needs sudo.

Build with snapcraft from the store (`sudo snap install snapcraft --classic`).
Classic confinement runs the app against the host's libraries, so the glibc
2.35 floor documented for the sidecar above applies to the host OS here. The
supported-host floor matches the deb's (Ubuntu 22.04 / Debian 12 or newer,
docs/RELEASE.md "AppImage specifics").

### Flatpak packaging

The Flatpak is a build-from-source manifest on the `org.freedesktop` 26.08
runtime, not an electron-builder target: `packaging/flatpak/` holds the
manifest set (app id `io.github.tuunanet.exoshelf`, the Flathub-shaped ID
ADR 0021 records, while the native formats keep `com.exoshelf.app`), and
`just package Flatpak` (scripts/package-flatpak.sh) regenerates the
dependency sources at the manifest's pinned release commit, runs
`flatpak-builder`, and exports
`dist-packages/exoshelf-<version>-x86_64.flatpak` via `flatpak
build-bundle`. It consumes no `just build` artifacts — everything compiles
inside the sandbox.

Tooling requirements:

- `flatpak`, `flatpak-builder` and `elfutils` (Debian/Ubuntu packages of
  the same names; `elfutils` provides `eu-strip`, which flatpak-builder
  runs after each module and only Recommends, so a
  `--no-install-recommends` install of the other two is not enough),
  plus the 26.08 runtime set from the flathub remote
  (`flatpak --user remote-add --if-not-exists flathub
  https://dl.flathub.org/repo/flathub.flatpakrepo`, then `flatpak --user
  install` the four refs `org.freedesktop.Platform//26.08`,
  `org.freedesktop.Sdk//26.08`,
  `org.freedesktop.Sdk.Extension.rust-stable//26.08`,
  `org.electronjs.Electron2.BaseApp//26.08`;
  flatpak-builder also pulls `org.freedesktop.Sdk.Extension.node24//26.08`,
  the manifest's second sdk-extension). ~2 GB, downloaded once.
- The source generators (pinned in scripts/gen-flatpak-sources.sh):
  `uv tool install
  git+https://github.com/flatpak/flatpak-builder-tools@9d86d336a39b9af38b86f114b6ce5820fe260f91#subdirectory=node`
  provides `flatpak-node-generator`; `uv` runs the cargo generator.
- `xvfb` for the `just check-flatpak` boot probe.

Pin discipline: the manifest pins a release tag, and the two
generated source JSONs must be regenerated from that tag's lockfiles
(`just flatpak-gen-sources <checkout>` does the checkout dance; the recipe
in `just package Flatpak` uses a throwaway worktree). The `commit:` field
is optional and must equal the tag when present: flatpak-builder resolves
the tag itself and rejects a mismatch, and the tagged commit cannot carry
its own SHA, so release prep pins the tag alone. The scripts refuse to
build when the pin and `package.json`'s version drift apart. The generated
JSONs are gitignored (4k-6k lines, above the repo's push gate) and
regenerate byte-for-byte. Build scratch (build tree, repo, flatpak-builder
state) defaults under `dist-packages/` and is relocatable for a warm cache
via `EXOSHELF_FLATPAK_BUILD_DIR` / `EXOSHELF_FLATPAK_REPO_DIR` /
`EXOSHELF_FLATPAK_STATE_DIR`. Details and the flathub-submission view:
packaging/flatpak/README.md. Gating: `just check-flatpak` installs the
bundle into a throwaway user installation and boot-probes it; CI pull
requests run only `just check-flatpak-manifest` (the recipe validation) and
the release workflow runs the full build + gate.

## E2E runtime

There is no external browser driver to install: Playwright's Electron
launcher (`e2e/fixtures/electron-app.ts`) spawns the `electron` binary from
`e2e/node_modules` pointed at the built `electron/dist/main.cjs` and
attaches to it directly. The only runtime dependency is the OS-level
`xvfb` package for headless Linux runs (see docs/TESTING.md).
`just test-e2e-release` exercises the release sidecar path via
`EXOSHELF_SIDECAR`; packaged-build smoke tests run the probe:
`EXOSHELF_BOOT_PROBE=1 dist-packages/linux-unpacked/exoshelf` with
`TEST_DATABASE_PATH`/`TEST_LIBRARY_PATH` set (the boot check is dev-only
except for that probe).

## PDFium shared library (PDF covers)

`pdf/render.rs` rasterizes PDF page 1 to a cover at import time using
`pdfium-render` (bindings-only); the actual `libpdfium.so` is downloaded
by `scripts/fetch-pdfium.sh` into `sidecar/pdfium/` (gitignored). Probe
order at runtime: `PDFIUM_LIB_DIR` → bundled resources → next to the
executable → the dev checkout's `sidecar/pdfium/` → the system loader.
When nothing binds, imports continue without PDF covers and the cover
tests skip. Bump `PDFIUM_BUILD` in the script when upgrading
pdfium-render.

Decision (recorded during the migration): the renderer engine does **not** replace this
pipeline — the renderer rasterizes whole documents for the reader, while
import-time covers need a per-file, no-UI rasterization in the sidecar;
native PDFium stays the import-time cover engine (docs/PDF.md).

## Debug-build performance

`[profile.dev.package."*"] opt-level = 2` compiles dependencies optimized
while exoshelf code stays unoptimized for fast iteration. Without it,
unoptimized `lopdf`/`image`/`png` made a 25-PDF import take ~15s in dev
builds (vs ~3s release); with it, ~5s and cover rasterization stops being
the bottleneck. The same rationale applies to the sidecar under Electron.
