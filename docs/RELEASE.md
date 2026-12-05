# Release and distribution

ExoShelf ships as native Linux packages built by CI from immutable `v*`
tags. This doc is the operating manual: what the artifacts are, how a
release is cut, and what is deliberately deferred.

**Packaging:** Electron packaging uses `electron-builder`
(`electron-builder.yml`). The deb/pacman/AppImage artifact set and the
packaging-gate philosophy carry over from the earlier releases.

## Artifacts

| Artifact                                   | Built by               | Purpose                                                                                                                                     |
| ------------------------------------------ | ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `exoshelf_<version>_amd64.deb`             | release workflow (tag) | Primary target: Ubuntu/Debian install via `sudo apt install ./…`                                                                            |
| `exoshelf-<version>-1-x86_64.pkg.tar.zst`  | release workflow (tag) | Arch/Manjaro install via `sudo pacman -U ./…`                                                                                               |
| `exoshelf-<version>-x86_64.AppImage`       | release workflow (tag) | Portable single-file build for other Linux setups, no installation, no host libfuse2; the artifact the appimage.github.io catalog lists     |
| `exoshelf-<version>-x86_64.AppImage.zsync` | release workflow (tag) | AppImageUpdate delta metadata for the AppImage; consumed transparently, nothing to install                                                  |
| `exoshelf_<version>_amd64.snap`            | release workflow (tag) | Input of the manual Snap Store publish workflow (`.github/workflows/snap-publish.yml`), released on a chosen channel, default `latest/edge` |
| `exoshelf-<version>-x86_64.flatpak`        | release workflow (tag) | Flatpak single-file bundle (`flatpak install ./…`); self-distributed from the release, not a store submission (docs/ADR/0021 as amended)    |
| `SBOM-exoshelf-<version>.cdx.json`         | release workflow (tag) | CycloneDX dependency inventory (issue #89, S-4), docs/SUPPLY_CHAIN.md                                                                       |
| `SHA256SUMS.txt`                           | release workflow (tag) | Checksums for the installers and the SBOM                                                                                                   |
| deb + pacman + AppImage + Flatpak          | `just package` (local) | Local packaging verification; same artifacts as the release                                                                                 |

Every package ships the desktop entry
(`usr/share/applications/exoshelf.desktop`), hicolor icons, the Electron
runtime, and the bundled sidecar binary plus
document worker (`resources/sidecar/exoshelf-worker`) plus PDFium resource.
`scripts/check-deb.sh` and `scripts/check-pacman.sh` gate the worker's
presence. A stable `vX.Y.Z` tag publishes a normal release, and the site
links to the latest release at `/releases/latest`. A `vX.Y.Z-pre.N` (or
`-rc.N`) tag publishes a GitHub pre-release: testers can install it, GitHub
keeps it out of `/releases/latest`, and the final `vX.Y.Z` follows it. The
version stays below 1.0 while the app is in active development; that is a
version number, not a release flag.

Prerelease artifact filenames keep the semver string
(`exoshelf_0.1.12-pre.1_amd64.deb`, `exoshelf-0.1.12-pre.1-x86_64.AppImage`), but
the package metadata cannot carry the hyphen. electron-builder writes
`0.1.12~pre.1` for the deb and `0.1.12_pre.1` for pacman, both of which
sort before the final `0.1.12`; the packaging gates apply the same
substitution before comparing.

### Desktop identity (branding vs technical identifiers)

Human-facing identity is **ExoShelf** everywhere it is displayed: the
electron-builder `productName` (package metadata, desktop-entry `Name`),
the native window title, and the sidebar heading. The ExoShelf rebrand
(post-0.1.12) renamed the human-facing strings and the technical
identifiers together — they were previously `TuxBooks` / `tuxbooks`,
appId `com.tuxbooks.app`, protocol `tuxbooks://`, and the
`tuxbooks`/`tuxbooks-worker` binaries. The values below are now the
stable anchors and must not be renamed casually — they pin install
paths, persisted data, protocol registration, and upgrade behavior.
Note the rename is not migrated: an install that ran a pre-rebrand
build keeps its data under `~/.local/share/com.tuxbooks.app` and the
rebranded app starts a fresh `com.exoshelf.app` directory:

| Identifier                                | Where                               |
| ----------------------------------------- | ----------------------------------- |
| `com.exoshelf.app`                        | appId, data dir under XDG data home |
| `exoshelf` (executable, `executableName`) | `/opt/ExoShelf/exoshelf`, WM class  |
| `exoshelf.desktop` / `Icon=exoshelf`      | desktop entry, hicolor icons        |
| `exoshelf://`                             | resource protocol                   |

The install dir follows `productName` (`/opt/ExoShelf`); the executable
name inside it stays `exoshelf`. The native window/taskbar icon is decoded
from the canonical `build/icons/` set at runtime (`appIcon()` in
`electron/main/index.ts`; extraResources copies it to `resources/icons`
in packaged builds). Modern Chromium no longer writes the legacy X11
`_NET_WM_ICON` property (verified empty on dev + packaged, with a decoded
image), so launcher/taskbar icon identity flows through the desktop entry
(`Icon=exoshelf` + `StartupWMClass=exoshelf`) — which is what the
packaging gate asserts.

## Packaging and the hardening checks

The packaged app is covered by two checks beyond the packaging gates
(issue #85, X-1..X-5):

- The boot probe doubles as the packaged hardening smoke: run the
  `dist-packages/linux-unpacked/exoshelf` binary (or the installed deb)
  with `EXOSHELF_BOOT_PROBE=1` and scratch `TEST_DATABASE_PATH` /
  `TEST_LIBRARY_PATH` overrides. A healthy run prints
  `[boot] renderer mounted` and the `exoshelf://` probe results.
- The renderer-isolation flags, the app UI CSP, the deny-by-default
  permission handlers, the navigation allowlist, and the external-link
  seam all ship in `app.asar`; the security E2E phase proves them live on
  the same `app://bundle` load path the packaged app uses.

## The packaging gate

`scripts/check-deb.sh` verifies the built deb's control metadata (package
name, exact version match, description, and no webkit dependency), the
extracted payload (Electron binary + executable sidecar + PDFium resource +
the runtime window icon), the glibc ABI floor for the sidecar and worker
(<= 2.35; docs/BUILD.md "Release sidecar ABI floor"), the desktop entry
(structure, `Name=ExoShelf`, `Icon=exoshelf`, plus `desktop-file-validate`
when installed), and hicolor icons.

`scripts/check-pacman.sh` verifies the Arch package's `.PKGINFO` (name,
version, `x86_64`, license, and non-empty description and packager), the
required dependency entries (and that the stale
`http-parser`/`libappindicator-gtk3` defaults are gone), the extracted
payload (Electron binary + executable sidecar and worker + PDFium + window
icon), the same glibc 2.35 floor, and the desktop entry and hicolor icons.
It reads the `.pkg.tar.zst` with `bsdtar`; install `libarchive-tools` on
Debian/Ubuntu.

`scripts/check-pacman-arch.sh` resolves the package's dependency transaction
inside a current `archlinux` container (`pacman -Sy`, then `pacman -U
--print`). The host-side gate checks what the metadata says; this one checks
that Arch can still satisfy it, so a dependency Arch has dropped fails the
build instead of a user's install. It needs docker or podman.

`scripts/check-appimage.sh` verifies the AppImage's embedded runtime and
payload (see "AppImage specifics" below).

CI builds the deb, pacman and AppImage targets and runs the packaging gates
on every packaging-relevant push; the release workflow builds the published
artifacts and runs the same gates before publishing.

## Cutting a release

Per the versioning policy in ROADMAP.md (pre-1.0: patch bumps for early
releases, `0.y.0` for milestone-scale points, `1.0.0` at exit criteria):

1. Bump the version in **one normal commit on main** with
   `scripts/bump-version.sh X.Y.Z` (use the full `X.Y.Z-pre.N` or
   `X.Y.Z-rc.N` string for a pre-release). It updates root `package.json`
   (the electron-builder source of truth), the Rust crate's
   `Cargo.toml`/`Cargo.lock`, and `frontend/package.json`. A stable version
   also moves the homepage badge in `site/index.html` and inserts the
   release into `build/appstream/com.exoshelf.app.appdata.xml`; a prerelease leaves
   both on the stable release the site advertises.
2. Draft the release notes with `just release-notes X.Y.Z` (the same
   prerelease suffix is accepted): the script
   writes `docs/release-notes/vX.Y.Z.md`, grouping the user-facing
   commits since the previous tag into **New** (`feat`), **Changed**
   (`refactor`, `perf`), and **Fixed** (`fix`) sections, plus the install
   instructions and the full-changelog link. Write the one-sentence
   summary, polish the bullets, add anything the draft missed (a security
   dependency bump, docs worth pointing at), and commit the file with the
   version bump. The release workflow publishes exactly this file and
   fails the release when it is missing, so the section shape never
   depends on memory.
3. Let CI go green on that commit.
4. Tag it: `git tag -a vX.Y.Z && git push origin vX.Y.Z`. The tag must
   point at a commit on main. Never move or reuse a tag; a bad build is
   fixed in the next version.
5. The release workflow then runs two jobs:
   - **verify** refuses a tag whose commit is not an ancestor of main, then
     runs the headless real-binary E2E suites (`just test-e2e`). That is the
     part a commit's CI run does not cover; its unit and integration suites
     were already green there, so a tag never publishes what has not been
     proven.
   - **publish** waits for approval of the `release` environment, which only
     accepts `v*` tags, then refuses to run unless the tag exactly matches
     the version in the packaging manifest and the committed notes file
     exists. It builds deb + pacman + AppImage + the Flatpak bundle, generates the SBOM
     (`just sbom`), writes `SHA256SUMS.txt` over the installers and the SBOM,
     and publishes the release with those notes and install instructions.
     A tag containing a `-` is published as a GitHub pre-release; a stable
     tag is published normally. Approve the deployment from the Actions run
     page when it reaches the environment gate. Self-approval is enabled
     because the repository has one maintainer; the gate makes publishing an
     explicit step.
6. Publish the snap: dispatch **Snap Store publish**
   (`.github/workflows/snap-publish.yml`) with the new tag. It downloads
   the release's `.snap`, verifies it against `SHA256SUMS.txt`, and
   publishes it on the chosen channel (default `latest/edge`; see
   "Snap specifics" for the deliberate channel choice). Step 5 never
   touches the store, so a store rejection cannot fail the release run.

### Pre-releases

A pre-release uses the same steps and the full semver everywhere: version
`0.1.12-pre.1`, notes `docs/release-notes/v0.1.12-pre.1.md`, tag
`v0.1.12-pre.1`. GitHub then marks the release as a pre-release, so it
never becomes `/releases/latest` and the site keeps advertising the last
stable version. The next stable release is a normal `v0.1.12` bump, with
its own notes file, cut from the commits that follow the pre-release.

Before tagging, run `just audit`: release builds must be free of
untriaged npm and RustSec advisories (docs/SUPPLY_CHAIN.md).

## AppImage specifics

Electron AppImages bundle the whole runtime (Electron + Chromium + Node).
The file also starts with the AppImage runtime, the binary that mounts the
image before our code runs. `electron-builder.yml` selects AppImage's
**static type2-runtime** (`toolsets.appimage: "1.0.3"`), which links FUSE
into the runtime itself, so users do **not** need `libfuse2`/`libfuse2t64`:
the legacy default `dlopen()`s `libfuse.so.2`, which Ubuntu 22.04+ no
longer installs by default.

Mounting still uses the `fusermount3` helper from the `fuse3` package, which
stock Ubuntu, Fedora and Debian desktops ship. On a minimal system or in a
container without it, run the image with `APPIMAGE_EXTRACT_AND_RUN=1` (or
`--appimage-extract-and-run`) to extract and start it without mounting.

Supported platforms: Ubuntu 22.04 and Debian 12 or newer. The static runtime
is not the limit on older releases, but the bundled sidecar and document
worker are built against the glibc 2.35 floor (docs/BUILD.md "Release sidecar
ABI floor"), so on Ubuntu 20.04 or Debian 11 they fail at start with
`GLIBC_2.35 not found`. The deb carries the same floor.

`scripts/check-appimage.sh` (`just check-appimage`) guards this: it asserts
the embedded runtime reports the type2-runtime, contains no `libfuse.so.2`
reference, and is statically linked, then checks the payload (desktop entry
plus AppStream metainfo), self-mounts the image when the host has a mount
helper, and boot-probes it on a scratch profile (`EXOSHELF_BOOT_PROBE=1`,
under Xvfb when the host has no display; on userns-restricted hosts it
retries once with `--no-sandbox`, because a mounted squashfs cannot host
the SUID sandbox helper). CI and the release workflow run it after
`just package`.

### The appimage.github.io catalog

The AppImage is also the ticket to the appimage.github.io catalog: listing
ExoShelf there is a one-file pull request pointing at this repository, and
the catalog's bot boots the newest release's x86_64 AppImage and builds the
listing page from what is inside it. What the image carries for that:

- the architecture token in the artifact name — the catalog's resolver
  picks the x86_64 build out of a release by it;
- AppStream metainfo (`build/appstream/com.exoshelf.app.appdata.xml`,
  packaged at `usr/share/metainfo/`): summary, license, screenshots, and
  the release list. The `*appdata.xml` suffix is what the catalog's page
  builder converts, and its AppDir lint runs `appstreamcli validate-tree`
  over the image, so the file keeps zero warnings: the reverse-DNS id
  pairs with the `com.exoshelf.app.desktop` copy under
  `usr/share/applications/`, which `scripts/check-appimage.sh` checks for
  drift from the generated desktop entry. `scripts/bump-version.sh`
  inserts each stable release; `just check-appimage` runs
  `appstreamcli validate-tree` when installed;
- the boot probe above, mirroring what the bot does before it screenshots.

Embedded update information is in: the image carries a
`gh-releases-zsync` string pointing at the release's
`.AppImage.zsync` asset, so AppImageUpdate (and app stores that support
it) can delta-update an installed copy. A GPG signature remains deferred
("Deliberate deferrals"); the catalog treats a missing signature as a
warning only.

## Pacman specifics

`electron-builder.yml` selects the `pacman` target, which electron-builder
labels beta upstream. fpm assembles the `.pkg.tar.zst`, so the build host
needs `bsdtar` for `.MTREE` and `zstd` for the tarball (Debian/Ubuntu:
`libarchive-tools` and `zstd`); `pacman` and `makepkg` are not required. The
artifact is `exoshelf-<version>-1-x86_64.pkg.tar.zst`, zstd-compressed, with
`pkgver = <version>-1` in `.PKGINFO`.

The depends list is explicit and follows the packaged binary's direct ELF
requirements. It is not electron-builder's default, which mirrors Arch's
system-linked `electron` package (`c-ares`, `ffmpeg`, `libevent`, ...): the
electron-builder runtime bundles its own ffmpeg/event/codec libraries and
links only the X/GTK stack. That default also still names `http-parser` and
`libappindicator-gtk3`, which Arch removed, and the `"default"` merge
keyword only exists from electron-builder 27. The list here adds
`hicolor-icon-theme` for the icon hierarchy and `xdg-utils` for
`shell.openExternal`. `scripts/check-pacman.sh` (`just check-pacman`) fails
the package if any required entry is missing or either stale package
returns, and `namcap` on the built package is clean.

Arch is rolling, so it always meets the sidecar's glibc 2.35 floor. The deb
and pacman packages carry the same sidecar and worker. CI also resolves the
package transaction in a current `archlinux` container, so a dependency Arch
drops from its repositories fails there instead of at install time.

## Snap specifics

The Snap Store target ships the same application payload as the native
packages in a classic-confinement snap named `exoshelf` (ADR 0020 records
the confinement decision and the alternatives it rejects). The artifact is
`exoshelf_<version>_amd64.snap`, built x64 only by the hand-authored
`snap/snapcraft.yaml`, deliberately not electron-builder's snap target. It
declares `base: bare` + `build-base: core24` and `grade: stable`. Its payload is
electron-builder's `dist-packages/linux-unpacked` tree: the same Electron
binary, `app.asar`, and `resources/sidecar/exoshelf`, `exoshelf-worker` and
`libpdfium.so` the other three formats carry. `chrome-sandbox` ships
root:root 4755, so Chromium's renderer sandbox works under classic and the
app starts without `--no-sandbox` (docs/BUILD.md "Packaging", ADR 0020 D3).

Channels: the release workflow packs, gates and attaches the `.snap` but
never touches the store; the store publish is **Snap Store publish**
(`.github/workflows/snap-publish.yml`), a manual dispatch run after a
release with the store identity, the tag, and the channel as inputs.
`edge` is the default; a publish to `beta`, `candidate` or `stable` is
accepted deliberately (the workflow announces the deviation, ADR 0020 D4).
The workflow confirms on the store info API that the chosen channel serves
the release's version before it reports success. It is also
`workflow_call`-able, the seam for calling it from `release.yml` if
publishing ever moves in-run (unattended strict publishing, ADR 0022).
Promotion as a separate act, moving an uploaded revision between channels
store-side, stays a deliberate manual store step. Publishing authenticates
with a snap-scoped credential secret (`SNAPCRAFT_STORE_CREDENTIALS` for
`exoshelf`, `SNAPCRAFT_STORE_CREDENTIALS_EXOSHELF_STRICT` for the strict
entry), a `snapcraft export-login` export scoped to the package_access,
package_push, package_update and package_release ACLs, enough to upload
and release on a channel and nothing broader.

The strict entry: `exoshelf-strict` (same ExoShelf title) ships the same
payload under strict confinement on a core24 base with staged libraries,
launching with `--no-sandbox` (ADR 0022: the probe measured Chromium's
namespace sandbox denied under strict, and the deliberate trade is
review-free publishing over renderer isolation; the classic snap stays the
renderer-sandboxed entry). It is not a release-workflow artifact: `just
snap-strict` packs it locally, `just check-snap-strict` gates it (zero
setuid/setgid entries, no chrome-sandbox), and publishing is manual:
attach the packed snap to the release (`gh release upload <tag> <snap>`)
and dispatch the Snap Store publish workflow with
`snap-name: exoshelf-strict`.

Classic confinement gets a manual store review: the request is a forum
store-requests topic, and reviews start within roughly two weeks of filing.
Until that review passes, the snap is validated by sideloading. `just
snap-install` runs `sudo snap install --dangerous --classic` plus the boot
probe, user-run because it needs sudo. `just check-snap` gates the packed
snap's payload and metadata. The store listing and the
first `stable` promotion are tracked separately (bd tuxbooks-6g1.5).

## Flatpak specifics

The Flatpak is a single-file bundle built from source on the
`org.freedesktop` 26.08 runtime with the Electron BaseApp (ADR 0021): the
manifest set lives in `packaging/flatpak/` under the Flathub-shaped app id
`io.github.tuunanet.exoshelf` (the native formats keep `com.exoshelf.app`,
so this build's app data separates into
`~/.var/app/io.github.tuunanet.exoshelf/` — moving a library across is the
documented one-time copy-over). The artifact is
`exoshelf-<version>-x86_64.flatpak`, built x64 only by `just package
Flatpak` (`scripts/package-flatpak.sh`: regenerate the dependency sources
at the manifest's pinned release commit, `flatpak-builder`,
`flatpak build-bundle`). Per release, bump the manifest's pin to the new
tag before packaging; `scripts/package-flatpak.sh` refuses to build while
the pin and `package.json`'s version drift (docs/BUILD.md "Pin
discipline"). It ships as a self-distributed release artifact:
it installs with `flatpak install --user ./exoshelf-<version>-x86_64.flatpak`,
**not** through the Flathub store — that submission is deferred
(docs/adr/0021-flathub.md "Update", bd tuxbooks-0f36.6).

The runtimes are not in the bundle: at install time flatpak resolves
`org.freedesktop.Platform//26.08`, the Electron BaseApp and their
extensions from the flathub remote (~2 GB on first install). That is
runtime hosting from the flathub project's CDN, which every Flatpak user
already has configured — it is not publication of ExoShelf in the Flathub
store, and no store review is involved.

Updates ride re-downloads: a bundle installs one exact version, and a newer
release is installed by downloading that release's `.flatpak` again
(`flatpak install` over the old version replaces it). There is no delta
mechanism and no auto-update channel — unlike the deb/pacman packages,
which upgrade in place from the same package name, and the AppImage, which
delta-updates through AppImageUpdate (see "Deliberate deferrals"). The
manifest keeps its `x-checker-data` for the eventual Flathub submission,
where the bot would open version-bump PRs; while self-distributed it has
no effect.

`scripts/check-flatpak.sh` (`just check-flatpak`) guards the bundle: it
asserts the version against `package.json` and the manifest's pin, installs
into a throwaway flatpak user installation, and boot-probes the installed
app under Xvfb (`EXOSHELF_BOOT_PROBE=1`, the exoshelf:// probe). CI pull
requests run only `just check-flatpak-manifest` (manifest parses, pin
matches, source generation deterministic); the full build + gate runs in
the release workflow, like the snap's pack-and-gate path.

## Deliberate deferrals

- **Signed artifacts:** `SHA256SUMS.txt` only. GPG/(sigstore) signing waits
  until there is key infrastructure and a distribution channel that
  consumes it; checksums over HTTPS from the GitHub release are the
  pre-1.0 baseline. Provenance today: every release artifact is built by
  the release workflow from an immutable `v*` tag of this repository, with
  the SBOM (S-4) publishing the exact dependency set the build resolved.
- **Update strategy:** AppImages embed update information and publish a
  `.AppImage.zsync` per release, so AppImageUpdate can delta-update an
  installed copy from the latest stable release. In-app auto-update is
  not built: deb installs upgrade in place via `apt` and pacman via
  `pacman -U` (same package name and identifier), AppImage is replaced by
  downloading the newer file or delta-updated by AppImageUpdate, and the
  Flatpak bundle is re-downloaded per release (no delta or auto-update
  channel; "Flatpak specifics" above). If
  in-app auto-update is ever required, that is `electron-updater` with
  signed manifests — a later decision (ROADMAP: "update strategy if
  later required").
- **Flatpak store submission:** the Flatpak ships as a self-distributed
  release artifact (see "Flatpak specifics" above), but publication in the
  Flathub store is deferred until Flathub's Generative AI policy changes:
  it forbids AI-authored content in submitted manifests, and this
  manifest recipe is agent-validated (bd tuxbooks-0f36.6,
  docs/adr/0021-flathub.md "Update"). The `exoshelf` snap name was
  registered on the Snap Store (2026-12-03) before the packaging work, so
  nobody else could take it.
