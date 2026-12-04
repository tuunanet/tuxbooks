# ADR 0021: ExoShelf ships on Flathub

Status: accepted
Date: 2026-12-04
Decides: Flathub distribution, reversing the documented no-Flatpak
deferral; the Flathub-only app ID `io.github.tuunanet.exoshelf` while the
native formats keep `com.exoshelf.app`; a build-from-source manifest on the
`org.freedesktop` 26.08 runtime; the `--filesystem=home` plus `/run/media`
permission set; updates through Flathub's `x-checker-data` bot; and app
data separated per delivery format with a documented copy-over
Relates to: ADR 0020 (the snap, the previous channel decision),
`docs/SUPPLY_CHAIN.md` (S-1), `docs/RELEASE.md` ("Deliberate deferrals",
the Flatpak bullet this reverses; the app-ID table), bd tuxbooks-0f36
Supersedes: the "Flatpak: not planned" bullet in `docs/RELEASE.md`
"Deliberate deferrals"

## Context

ExoShelf ships as deb, pacman, and AppImage packages plus the classic snap
(ADR 0020). Flathub is the one major desktop channel left, and the largest:
it is the default store in GNOME Software and KDE Discover. The no-Flatpak
deferral (`docs/RELEASE.md` "Deliberate deferrals") was set when coverage
was deb, pacman, and AppImage; since then the snap shipped and the
appimage.github.io catalog listing merged, so the coverage argument
thinned. This ADR reverses the deferral the way ADR 0020 reversed the
no-snap one.

The app ID is the constraint that shapes every other choice. Flathub's
current requirements forbid app IDs ending in generic terms, with `.app`
explicitly listed, and linter exceptions for app-ID rules are never
granted. `com.exoshelf.app` is not submittable as-is. The domain-control
rule compounds it: Flathub derives the verification domain by reversing
the ID, so any `com.exoshelf.*` ID resolves to `exoshelf.com`, which is
not owned. The `exoshelf.app` domain would not help; Flathub reverses the
ID. A rename after acceptance forces a full resubmission, so
the ID had to be settled before any submission work.

## Decisions

### D1. The Flathub ID is io.github.tuunanet.exoshelf; com.exoshelf.app stays native-only

Flathub gets `io.github.tuunanet.exoshelf`. An `io.github.<user>.<repo>`
ID verifies free through the repo-owner GitHub login, and tuunanet/exoshelf
is that repo. The native formats keep `com.exoshelf.app`: deb, pacman,
AppImage, the snap, and the appimage.github.io catalog entry.
`com.exoshelf.app` is pinned because it is the appId and it sets the data
directory under XDG data home (`docs/RELEASE.md`); changing it would
migrate every existing install's data for no user-visible gain. One ID
per delivery channel, each settled for its own store's rules.

### D2. The manifest builds from source

Generated sources come from the pinned npm and Cargo lockfiles, and
PDFium ships at the build `scripts/fetch-pdfium.sh` pins (`PDFIUM_BUILD`,
`chromium/7881`; the `docs/SUPPLY_CHAIN.md` S-1 pin), with the checksum
Flathub requires for prebuilt third-party binaries. Electron
comes through `org.electronjs.Electron2.BaseApp` with Zypak as the zygote
proxy: Flatpak content cannot carry setuid, so the SUID `chrome-sandbox`
route the snap uses (ADR 0020, D3) is unavailable and Chromium's sandbox
needs the proxy.

### D3. The runtime is org.freedesktop 26.08

The current stable runtime, supported to 2028-09.

### D4. Permissions: --filesystem=home plus /run/media

The library is local-first with arbitrary watched folders and sync reads
cloud-synced folders, so the sandbox sees `--filesystem=home`; `/run/media`
covers libraries on external drives. Anything narrower or wider is a
documented manual `flatpak override`, not a manifest change.

### D5. Updates ride the x-checker-data bot

The manifest carries `x-checker-data`, so Flathub's bot opens a
version-bump PR per release. Merging that PR is the whole release-process
impact; there is no `release.yml` wiring initially.

### D6. App data is separated per delivery format

The Flatpak build reads and writes its own data directory under
`~/.var/app/io.github.tuunanet.exoshelf/`, not the native install's
`com.exoshelf.app` directory. Moving an existing library across is a
one-time copy-over, documented.

## Rejected alternatives

1. **Extra-data repackage of the released payload.** Wrapping the existing
   AppImage or deb payload with extra-data is allowed but discouraged for
   open-source apps, and it puts the shipped artifact one step further
   from the source the repo already builds from pinned inputs.
2. **Keeping the deferral.** Its coverage premise thinned: the snap
   shipped (ADR 0020) and the appimage.github.io listing merged. Holding
   the line would leave the default-store channel unserved while every
   other major channel is served.
3. **A `com.exoshelf.ExoShelf`-style ID.** The capitalized final component
   dodges the generic-term rule but still reverses to `exoshelf.com` under
   the domain-control rule, so it fails verification the same way.
4. **Renaming the project-wide ID to the Flathub shape.** `com.exoshelf.app`
   is pinned: it sets the native data dir and it is the catalog entry's
   identity. A rename would migrate every existing install's data
   directory to satisfy one store.

## Consequences

- The review cycle is a wait: submission is a PR to flathub/flathub, their
  buildbot builds it, then a manual review of metadata, permissions, and
  desktop integration that runs days to weeks. Until the app is live, the
  README and RELEASE.md keep their current claims; flipping them is a
  later ticket gated on acceptance (bd tuxbooks-0f36.7).
- The runtime pins a date: `org.freedesktop` 26.08 is supported to
  2028-09, and bumping it before then is deliberate maintenance.
- There is one more metainfo variant, and it diverges from the native one
  on purpose: the Flathub build's metainfo carries the `io.github` ID
  while `build/appstream/com.exoshelf.app.appdata.xml` keeps the native
  ID.
- Each release gains one more PR to merge: the flathub-bot version bump.

## Update: self-distribution, Flathub store deferred (2026-12-04)

The channel decision changed the same day: the Flathub store submission is
deferred (bd tuxbooks-0f36.6), and the Flatpak ships as a
self-distributed GitHub release artifact instead (bd tuxbooks-0f36.8).
The cause is Flathub's Generative AI policy, which forbids AI-authored
content in submitted manifests: the manifest recipe here is
agent-validated (tuxbooks-0f36.5), and re-authoring the submitted
manifest by hand is the user's call, not the agent's. The submission can
be revisited when the policy changes or that re-authoring happens.

Standing: the app ID (D1), the build-from-source manifest (D2), the 26.08
runtime (D3), the permission set (D4), and the app-data separation (D6)
are unchanged — they shape the self-distributed bundle exactly as they
shaped the planned submission. The manifest keeps `x-checker-data` for
the day the submission happens.

Changed: D5's mechanics for this channel. While self-distributed there is
no flathub bot to open version-bump PRs, so the one maintainer step per
release is: re-pin the manifest to the new tag, regenerate the two source
JSONs at that commit (`just flatpak-gen-sources`), and commit both with
the version bump; the release workflow builds and gates the bundle, so
"there is no `release.yml` wiring" no longer holds. Users update by
re-downloading the release's `.flatpak` — no delta, no auto-update
channel (docs/RELEASE.md "Flatpak specifics") — so D5's bot-driven update
story applies only to the future store path.
