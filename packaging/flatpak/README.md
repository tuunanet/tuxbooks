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
| `generated-sources.json`                   | npm/pnpm dependency sources, generated from `pnpm-lock.yaml`; branch-local, not committed                                          |
| `cargo-sources.json`                       | crate sources, generated from `sidecar/Cargo.lock`; branch-local, not committed                                                    |

The two generated files stay out of git history: the repo's push gate
caps files at 500 lines and these run 4k-6k. Regenerate them on the
commit the manifest pins (below) before building, and carry them in the
flathub/flathub submission PR.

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

Submission (the flathub/flathub PR) is the next ticket after this one;
the files here are its payload.
