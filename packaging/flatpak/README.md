# Flathub packaging (io.github.tuunanet.exoshelf)

The Flathub manifest set for ExoShelf (ADR 0021,
`docs/adr/0021-flathub.md`; bd tuxbooks-0f36). Flathub-only on purpose:
the native formats (deb, pacman, AppImage, snap) keep
`com.exoshelf.app`; this build carries the `io.github.tuunanet.exoshelf`
ID Flathub's rules require and ships from source on the
`org.freedesktop` 26.08 runtime with the Electron BaseApp and Zypak.

| File                                       | Role                                                                                                                               |
| ------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------- |
| `io.github.tuunanet.exoshelf.yml`          | the manifest; the file a flathub/flathub submission PR carries                                                                     |
| `io.github.tuunanet.exoshelf.metainfo.xml` | AppStream metadata, ID matched to the app ID; derived from `build/appstream/com.exoshelf.app.appdata.xml`, which stays native-only |
| `io.github.tuunanet.exoshelf.desktop`      | desktop entry (`StartupWMClass=exoshelf`)                                                                                          |
| `generated-sources.json`                   | npm/pnpm dependency sources, generated from `pnpm-lock.yaml`; gitignored build output (regenerable byte-for-byte)                  |
| `cargo-sources.json`                       | crate sources, generated from `sidecar/Cargo.lock`; gitignored build output (regenerable byte-for-byte)                            |

The two generated files are build outputs, not sources: the repo's push
gate caps files at 500 lines and these run 4k-6k, and the manifest pins
the tag they must match, so they regenerate on demand
(`git check-ignore` keeps them out of `git status`) and are carried in
the flathub/flathub submission PR when that happens.

## Regenerating the sources files

The two generated JSONs must always match the lockfiles **at the tag the
manifest pins** (`type: git` source in the manifest). The flathub update
bot bumps the tag/commit per release (ADR 0021 D5); regenerating the JSONs
for that new tag is the maintainer step that rides the same PR:

```sh
git checkout v0.2.3   # or the release commit the manifest pins
just flatpak-gen-sources
```

which needs `flatpak-node-generator` (one-time: `uv tool install
git+https://github.com/flatpak/flatpak-builder-tools.git#subdirectory=node`)
and `uv`; exact pins in `scripts/gen-flatpak-sources.sh`. Regenerate on
the release commit, never against a main-only lockfile: the pnpm lockfile
drifts between releases.

## Building locally

The packaging pipeline wraps the whole flow: `just package Flatpak`
(scripts/package-flatpak.sh) regenerates the sources at the pinned commit,
runs flatpak-builder, and exports
`dist-packages/exoshelf-<version>-x86_64.flatpak`; `just check-flatpak`
installs that bundle into a throwaway user installation and boot-probes it
(docs/BUILD.md "Flatpak packaging"). The manual path:

With flatpak + flatpak-builder installed and the 26.08 runtime set
present (`org.freedesktop.Platform`/`Sdk` //26.08,
`org.electronjs.Electron2.BaseApp` //26.08,
`org.freedesktop.Sdk.Extension.rust-stable` //26.08,
`org.freedesktop.Sdk.Extension.node24` //26.08):

```sh
flatpak-builder --user --force-clean --repo=/tmp/exoshelf-flatpak-repo \
  /tmp/exoshelf-flatpak-build packaging/flatpak/io.github.tuunanet.exoshelf.yml
flatpak-builder --user --run /tmp/exoshelf-flatpak-build \
  packaging/flatpak/io.github.tuunanet.exoshelf.yml exoshelf
```

Lint before submitting (what flathub's review runs):

```sh
uvx flatpak-builder-lint packaging/flatpak/io.github.tuunanet.exoshelf.yml
```

Submission (the flathub/flathub PR) is deferred, not dead: the Generative
AI policy pause is recorded in bd tuxbooks-0f36.6 and ADR 0021's
"Update" section, and until it resolves the bundle ships as a GitHub
release artifact built from these files (bd tuxbooks-0f36.8).
