# ADR 0020: The Snap ships classic confinement

Status: accepted
Date: 2026-12-03
Decides: Snap Store distribution under the reserved `exoshelf` name with
classic confinement on a bare base, a hand-authored `snapcraft.yaml` that
packages electron-builder's `linux-unpacked` output, the root-owned SUID
`chrome-sandbox` inside the snap, and the latest/edge-then-manual-stable
publishing flow
Relates to: ADR 0001 (sandboxed document worker), `docs/BUILD.md` (Packaging;
Electron runtime binary; Release sidecar ABI floor), `docs/RELEASE.md` (Snap
specifics), bd tuxbooks-6g1

## Context

ExoShelf ships as deb, pacman, and AppImage packages built by
electron-builder, with Snap explicitly deferred (`docs/RELEASE.md`
"Deliberate deferrals"). The `exoshelf` snap name was registered on the Snap
Store on 2026-12-03 (commit cfaa18b) to hold the identity; the store is now
the fourth distribution target.

The renderer sandbox is the constraint that shapes every other choice. Since
Ubuntu 23.10 sets `kernel.apparmor_restrict_unprivileged_userns = 1`,
Electron's Chromium sandbox needs either the root-owned SUID
`chrome-sandbox` helper or unprivileged user namespaces; the dev checkout
already handles this with `just setup-sandbox` (`docs/BUILD.md` "Electron
runtime binary").

Under strict confinement, neither branch of that choice survives. Snap
content must not carry setuid bits, so `chrome-sandbox` cannot ship
root:root 4755; the browser-support interface's `allow-sandbox` option would
restore namespace sandboxing, but the Snap Store reserves it for vetted
publishers. electron.build's documentation notes the store rejects other
uploads requesting it, and electron-builder strips `chrome-sandbox` and
launches with `--no-sandbox` under strict. A strict snap's AppArmor profile
can also block user namespaces outright. No setuid, no namespaces,
`--no-sandbox`. That is the tuxbooks-era failure mode.

electron-builder's own snap target does not rescue this. Its classic
launcher rewrites XDG directories by symlinking against the real HOME, the
wrong model under classic. On Ubuntu 26.04 the rust-coreutils `head`
change makes it try to rmdir real user directories and exit silently
(electron-builder issue #9704; the Obsidian breakage of May 2026; upstream's
core24 fix PR #9517 explicitly does not repair the legacy launcher path).
Its generated yaml would also move the payload out of our control.

## Decisions

### D1. Classic confinement on a bare base

The snap is hand-authored at `snap/snapcraft.yaml` with `base: bare` and
`build-base: core24`, `confinement: classic`, `grade: stable`, x64 only.
Classic is what keeps the sandbox possible: snap squashfs mounts are
nodev,ro but not nosuid, so the SUID helper keeps working, and classic
leaves the real home and XDG layout alone. `base: bare` keeps the payload to
exactly what electron-builder produced. A classic app runs against the
host's libraries regardless, so a full base rootfs would be dead weight.

### D2. The payload is electron-builder's linux-unpacked tree

The snap packages `dist-packages/linux-unpacked`, the same binaries the
deb, pacman and AppImage ship: the Electron binary, `app.asar`, and
`resources/sidecar/exoshelf`, `exoshelf-worker`, and `libpdfium.so`. No
snapcraft nodejs or rust build: the sidecar and worker still come from the
pinned-glibc container build (`just sidecar-release`), and the snap reuses
the proven artifact instead of building a second one.

### D3. chrome-sandbox ships root:root 4755; the app starts without --no-sandbox

Chromium's renderer sandbox works under classic through the SUID helper, the
same mechanism `just setup-sandbox` provides in a dev checkout. No XDG
rewriting and no command-chain wrappers: the snap is a container around the
ordinary app, not a rearrangement of it.

### D4. Publishing is edge-first; stable promotion is manual

The release workflow packs `exoshelf_<version>_amd64.snap` and publishes it
to `latest/edge` using the `SNAPCRAFT_STORE_CREDENTIALS` secret. The
credential is a `snapcraft export-login` export scoped to the
package_access, package_push, package_update, and package_release ACLs,
enough to upload and release on a channel and nothing broader. Promotion to
`stable` is a deliberate manual store step. Local gates: `just snap` packs,
`just check-snap` verifies the payload and metadata, and `just snap-install`
sideloads with `sudo snap install --dangerous --classic` and runs the boot
probe (user-run, since it needs sudo).

### D5. Classic confinement requires a manual store review

The Snap Store reviews classic confinement snaps by hand; the request is a
forum store-requests topic, and reviews start within roughly two weeks of
filing. Until the review passes, distribution is edge plus sideload.

## Rejected alternatives

1. **Strict confinement + interfaces.** It cannot provide a working Chromium
   sandbox for this app: setuid is banned for snap content, and
   `allow-sandbox` on the browser-support interface is reserved by the store
   for vetted publishers, so the app would ship `--no-sandbox`. The library
   model also does not fit strict's sandbox: libraries on external or
   network mounts and the real-home layout are outside what strict's
   interfaces offer.
2. **electron-builder's snap target.** Its classic launcher rewrites XDG
   directories against the real HOME and, on Ubuntu 26.04, tries to rmdir
   real user directories and exits silently (#9704); its generated yaml
   removes our control over the payload.
3. **Building the whole app inside snapcraft (nodejs/rust plugins).** It
   duplicates the existing pinned-glibc release pipeline in a second
   toolchain; the linux-unpacked dump reuses proven artifacts instead.

## Consequences

- Ubuntu 23.10+ installs keep a working renderer sandbox: the SUID helper
  rides in the snap, and nothing launches with `--no-sandbox`.
- The glibc floor moves to the host. Classic runs the app against host
  libraries, so the sidecar's glibc 2.35 floor (`docs/BUILD.md` "Release
  sidecar ABI floor") applies to the host OS exactly as it does for the deb.
- Classic trades snapd's sandbox for the app's own: the snap runs with the
  user's authority, the same model as the deb and the AppImage. That trade
  is why the store review is manual (D5) and why stable promotion stays a
  deliberate step.
- Availability is phased: every tagged release lands in `latest/edge`
  immediately; `stable` follows the review and the first deliberate
  promotion.
- The deb, pacman and AppImage channels are unchanged; the snap adds a
  channel, it does not replace one.

## Update: the store publish moves out of the release workflow (2026-12-05)

The first tagged release whose upload reached the store (v0.2.4) failed as
a release: the store rejected the upload while the classic-confinement
review was pending (D5), and that rejection turned the whole release run
red (run 47499654923) although every other artifact was published. The
release workflow now stops at packing, gating (`just check-snap`) and
attaching `exoshelf_<version>_amd64.snap` to the GitHub release; the store
upload lives in `.github/workflows/snap-publish.yml`, a manually
dispatched (and `workflow_call`-able) workflow run after a release with
the tag and the channel as inputs. Verification rides with it: checksum
against the release's `SHA256SUMS.txt`, then a store info API check that
the chosen channel serves the release's version.

Standing: D1–D3 and D5 are untouched — confinement, payload, SUID helper,
and the manual classic review all hold. D4's principle holds too:
publishing stays a deliberate human act, and the deliberate step is now
the dispatch itself, channel choice included (`edge` is the default;
publishing straight to another risk level is accepted but announced).
Changed: D4's mechanism — "the release workflow … publishes it to
`latest/edge`" no longer holds; the edge publish happens when the
maintainer runs the dispatch, not when the tag does. The `workflow_call`
trigger is reserved for the strict-confinement experiment (bd
tuxbooks-6g1.7): strict would remove D5's manual review, which is the only
thing standing between this store target and unattended publishing.
