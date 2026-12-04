<p align="center">
  <a href="https://exoshelf.github.io/">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="brand/exoshelf.png">
      <img alt="ExoShelf" src="brand/exoshelf.png" width="200">
    </picture>
  </a>
</p>

<h1 align="center">ExoShelf</h1>

[![CI](https://github.com/tuunanet/exoshelf/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/tuunanet/exoshelf/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/tuunanet/exoshelf?include_prereleases&label=release)](https://github.com/tuunanet/exoshelf/releases)
[![License: GPL v3](https://img.shields.io/github/license/tuunanet/exoshelf)](LICENSE.md)
[![Platform: Linux](https://img.shields.io/badge/platform-Linux-fcc624?logo=linux&logoColor=black)](docs/BUILD.md)
[![CodeFactor Grade](https://www.codefactor.io/repository/github/tuunanet/exoshelf/badge)](https://www.codefactor.io/repository/github/tuunanet/exoshelf)
[![Coverage](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/tuunanet/exoshelf/badges/coverage.json)](docs/COVERAGE.md)

ExoShelf is a local-first ebook library and reader for Linux. Point it at a
folder of EPUB and PDF files. ExoShelf indexes the metadata and covers into a
local SQLite database, keeps your collections and reading progress, and opens
each book in a reader. Optional sync moves that state between machines through
a folder that a cloud client such as Dropbox, Google Drive, Nextcloud, or
Syncthing already mirrors. ExoShelf does not call the provider API, and you do
not need an account. The app works offline and is free software under the GPL.
<br clear="left">

![ExoShelf in action: the library bookshelf with covers, collections, and reading progress](docs/images/exoshelf.png)

## Features

- A bookshelf view with covers, format badges, and reading progress
- Collections and multi-select to organize many books at the same time
- The library shows the books from each folder that you add (watched folders)
- An EPUB reader with custom fonts, themes, and a two-page spread
- A PDF reader with smooth zoom, dark mode, and presentation mode
- Bookmarks, highlights, and notes in both readers
- Search in the library and search inside a book (Ctrl+F)
- A reading position for each book, so that the book opens where you stopped
- Keyboard shortcuts for the main commands, and a list of all shortcuts in
  Settings
- Optional sync of your reading state between machines (see [Sync](#sync))

## Screenshots

<p align="center">
  <img src="site/img/epub-reader.png" alt="The EPUB reader: a two-page spread with highlighted passages and the appearance panel" width="49%">
  <img src="site/img/pdf-reader.png" alt="The PDF reader: a page in the dark theme with the appearance panel open" width="49%">
</p>
<p align="center">The EPUB reader and the PDF reader</p>

## Requirements

- Linux on an x86_64 processor. There are no packages for ARM.
- glibc 2.35 or newer: Ubuntu 22.04, Debian 12, or a current Arch or Manjaro.
- EPUB 2, EPUB 3, or PDF files. ExoShelf has no support for DRM-protected
  EPUB files.

## Install

Download the package for your distribution from the
[releases page](https://github.com/tuunanet/exoshelf/releases). ExoShelf is
pre-1.0 software. A new release can change the format of the library database.

```sh
# Ubuntu and Debian
sudo apt install ./exoshelf_<version>_amd64.deb
# Arch and Manjaro
sudo pacman -U ./exoshelf-<version>-1-x86_64.pkg.tar.zst
# Other Linux distributions: portable, no installation necessary
chmod +x exoshelf-<version>-x86_64.AppImage && ./exoshelf-<version>-x86_64.AppImage
# Flatpak bundle from the release
flatpak install --user ./exoshelf-<version>-x86_64.flatpak
```

Check each download against `SHA256SUMS.txt` in the same release. ExoShelf
ships a Flatpak bundle in each release; its runtimes install from the
flathub remote at install time, which is runtime hosting, not the Flathub
store. ExoShelf is not published on Flathub. The snap is published on the
Snap Store edge channel since v0.2.3; only the stable channel awaits
Canonical's classic-confinement review. The packages above, including the
Flatpak bundle, are how you install ExoShelf.
[docs/RELEASE.md](docs/RELEASE.md) describes the release process, the
packages, and the snap's status.

## First steps

1. Start ExoShelf.
1. Select **Import** in the library header, then **Import Folder…** to add a
   folder of books.
1. Wait until ExoShelf has indexed the books. The bookshelf shows their covers.
1. Select a book to open it in the reader.
1. To manage the folders, open **Settings > Watched folders**.

You can also select **Import Files…** to add single files. When you import a
single file, ExoShelf watches the folder that contains the file. The library
shows the books from all watched folders. When you remove a folder in Settings,
its files stay on disk, and its books leave the library.

## Sync

ExoShelf can synchronize your reading state between machines. It uses a sync
folder. This is a folder that a cloud client already mirrors on each machine.
Examples are Dropbox, Google Drive, Nextcloud, and Syncthing. ExoShelf writes
only in its `ExoShelf` subfolder, or moves that subfolder aside under a
timestamped name. It never overwrites a file in the sync folder. It does not
call the provider API, and you do not need an account.

To enable sync:

1. Open **Settings**.
1. Open the **Sync** tab.
1. Select the sync folder.

Sync shares reading progress, annotations, metadata overrides, collections,
and cover overrides. The catalog, the file paths, and the watched folders stay
local, because they are different on each machine. When a sync operation
fails, the **Sync** tab shows the issue and an action such as **Retry**.
[docs/SYNC.md](docs/SYNC.md) describes the complete rules.

## Security

ExoShelf opens untrusted files, but it does not trust them. By default,
nothing leaves your machine. There is no backend, no account, and no network
dependency. The app works offline. It keeps all data in a SQLite database and
in a cover cache in your user profile.

- **Book parsing is isolated.** A short-lived worker process parses each file.
  The worker uses Landlock to deny itself access to the file system and
  seccomp to block network sockets. rlimits and a hard deadline stop a worker
  that runs too long.
- **The interface is sandboxed.** The UI has no Node.js access. It
  communicates with a small Rust service over a strict IPC channel with an
  allowlist. A fixed CSP gates navigation, permissions, and external links.
- **CI controls the supply chain.** The npm gate stops the build on untriaged
  high or critical advisories. The RustSec gate stops it on any untriaged
  finding, and a weekly workflow looks for new findings. ExoShelf denies
  dependency install scripts by default and approves each one separately. A
  JavaScript dependency must be 30 days old before it enters the tree. Each
  release includes a CycloneDX SBOM next to `SHA256SUMS.txt`.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) describes the process model and
the window hardening. [docs/SUPPLY_CHAIN.md](docs/SUPPLY_CHAIN.md) describes
the dependency policy.

## Data and recovery

By default, ExoShelf keeps the database and the cover cache in
`~/.local/share/com.exoshelf.app`. It keeps the settings and the browser
caches in the Electron configuration directory under `~/.config`. The
**Application Data** tab in Settings shows each data item, its size, and the
watched folders. It clears only the caches that the app can build again.

If the app does not start, it shows a dialog with the paths and a recovery
command. If ExoShelf cannot open the database, it keeps the database under a
new name with a timestamp and creates a new database. You can also use these
options from a terminal:

| Option         | Function                                                           |
| -------------- | ------------------------------------------------------------------ |
| `--help`       | Shows all options                                                  |
| `--version`    | Shows the version                                                  |
| `--dry-run`    | Shows the app data locations and sizes. Changes nothing.           |
| `--reset-data` | Clears the app data and the caches. Does not touch the book files. |

## Development

<a id="getting-started"></a>

### Stack

- **Desktop:** Electron (Chromium) with a Rust sidecar that speaks JSON-RPC
  over stdio (tokio, serde, sqlx with SQLite, thiserror, proptest)
- **Frontend:** React 19, TypeScript in strict mode, Vite, Tailwind CSS 4,
  shadcn/ui
- **Readers:** the Readium TypeScript toolkit for EPUB, PDFium compiled to
  WebAssembly for PDF
- **Testing:** Vitest with React Testing Library, Playwright Test (Electron
  API), cargo test
- **Tooling:** pnpm, just, vite-plus (`vp`: Vite, Vitest, oxlint, oxfmt),
  rustfmt, clippy, GitHub Actions

### Prerequisites

You need Rust (stable) and the [vite-plus CLI](https://viteplus.dev/) (`vp`).
`vp` supplies Node (version 22.18 or later, or 24.11 or later) and selects the
pnpm 10 version of this repository. You do not need a Node version manager. If
you do not use `vp`, install Node and pnpm yourself. `pnpm install` installs
the local `vp` binary in each case.

### Build and run

```sh
curl -fsSL https://vite.plus | bash   # one-time vp install
vp install
just dev        # Electron window with hot reload (Vite renderer + Rust sidecar)
just build      # release build (renderer, Electron main/preload, sidecar binary)
```

Use `just` as the main entry point. The `just` recipes also control the Rust
sidecar, the E2E tests, and the packages.

### Commands

| Command                | Function                                                                    |
| ---------------------- | --------------------------------------------------------------------------- |
| `just dev`             | Runs the app in development mode with hot reload                            |
| `just build`           | Builds the release: renderer, Electron main and preload, sidecar binary     |
| `just test`            | Runs all unit tests (Rust and frontend) at the same time                    |
| `just test-rust`       | Runs `cargo test`: unit, integration, and property tests                    |
| `just test-frontend`   | Runs the frontend unit tests with the coverage floors                       |
| `just test-e2e`        | Runs the desktop E2E tests, headless on Linux with Xvfb                     |
| `just test-e2e-headed` | Runs the empty and the seeded E2E suites on your display                    |
| `just lint`            | Runs clippy (`-D warnings`), oxlint, actionlint, and the Electron typecheck |
| `just format`          | Runs rustfmt and oxfmt                                                      |
| `just check`           | Runs the full gate: format check, lint, typecheck, and tests                |

For frontend work only, you can use `vp` directly:

| Command                                   | Function                                                             |
| ----------------------------------------- | -------------------------------------------------------------------- |
| `vp check`                                | Runs the oxfmt check and oxlint in one pass                          |
| `vp fmt`                                  | Formats the repository. `vp fmt --check` only checks.                |
| `vp lint`                                 | Runs oxlint on the frontend scope                                    |
| `pnpm --filter frontend exec vp test run` | Runs the frontend unit tests. Add a path for one file.               |
| `vp run frontend:test`                    | Runs the cached frontend unit tests (the task that `just test` uses) |
| `vp run frontend:build`                   | Runs the cached renderer build (typecheck and bundle)                |
| `vp -C frontend build`                    | Builds the renderer for production                                   |
| `vp -C frontend dev`                      | Starts the renderer dev server on port 1420                          |

The two `vp run` tasks cache their results. If the tree did not change, the
task replays the recorded run in milliseconds. If an input changed, the task
runs again and shows the file that changed. `pnpm exec vp run --no-cache <task>`
skips the cache. `vp cache clean` resets the cache.

The configuration is in the root `vite.config.ts` (lint and format rules) and
in `frontend/vite.config.ts` (app build and test setup). The pre-commit hook
runs `vp fmt` on the staged files and a typecheck.

To run one part, use `cargo test --manifest-path sidecar/Cargo.toml` for the
Rust tests. Add a file path to the `vp test run` command to run one frontend
test file.

The E2E tests need the `xvfb` package (`sudo apt install xvfb` on Debian and
Ubuntu). You can run `just test-e2e` from SSH or CI, with no desktop session.
See [docs/TESTING.md](docs/TESTING.md).

### Project layout

```
frontend/            React app (presentation only)
electron/            Electron main and preload (bundled TypeScript)
sidecar/             Rust sidecar: rpc, commands, domain, services, repository, db, epub, pdf, sync, worker
sidecar/migrations/  SQLx migrations (embedded; they run automatically)
e2e/                 Playwright suites, environment bootstrap, watchdog
tests/fixtures/      committed test data (books/minimal.epub, books/minimal.pdf)
artifacts/e2e/       E2E failure artifacts (screenshots, logs; gitignored)
docs/                architecture, database, epub, pdf, sync, testing, performance
scripts/             fixture and icon generators, build helpers, audit and coverage gates
```

### Packages

`just package` builds the Linux packages into `dist-packages/`. The recipe
runs `just build` first. The sidecar build needs docker or podman, because it
compiles against the glibc 2.35 floor in a container
([docs/BUILD.md](docs/BUILD.md)). Set `EXOSHELF_SIDECAR_HOST_BUILD=1` to skip
the container, but the binary is then not portable.

```sh
just package                       # deb, pacman, and AppImage
just package deb                   # one target
just package "deb pacman AppImage" # several targets
```

The pacman target needs `bsdtar` and `zstd` (`libarchive-tools` and `zstd` on
Debian and Ubuntu). `just check-deb`, `just check-pacman`, and
`just check-appimage` test the packages. `just check-pacman-arch` resolves the
pacman dependencies in an Arch container. `just sbom` writes the CycloneDX
SBOM.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request. The
procedure is:

1. Fork the repository and create a branch from `main`.
1. Keep each pull request to one task.
1. Run `just check`.
1. Open the pull request against `main`. Describe the change and how you
   tested it.

To enable the git hooks, run `just setup-hooks`. The hooks format the staged
files and run a typecheck when you commit. To report a bug, open an issue.
[CONTRIBUTORS.md](CONTRIBUTORS.md) lists the contributors.

## Documentation

Start with [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). It describes the
process model and the module boundaries. Other documents:

- [docs/DATABASE.md](docs/DATABASE.md): the database schema and the migrations
- [docs/EPUB.md](docs/EPUB.md) and [docs/PDF.md](docs/PDF.md): the readers
- [docs/PERFORMANCE.md](docs/PERFORMANCE.md): the reader rendering and the
  performance budgets
- [docs/SYNC.md](docs/SYNC.md): the folder sync
- [docs/TESTING.md](docs/TESTING.md): the test layers and the E2E tests
- [docs/BUILD.md](docs/BUILD.md) and [docs/RELEASE.md](docs/RELEASE.md): the
  build flavors, the packages, and the releases
- [docs/STANDARDS.md](docs/STANDARDS.md) and [docs/COVERAGE.md](docs/COVERAGE.md):
  the coding standards and the coverage floors
- [docs/SUPPLY_CHAIN.md](docs/SUPPLY_CHAIN.md): the dependency policy
- [ROADMAP.md](ROADMAP.md): the current focus and the plans

AI agents: read [AGENTS.md](AGENTS.md) first.

## License

GPL-3.0-or-later. See [LICENSE.md](LICENSE.md). The ExoShelf logo is original
artwork with the same license. See [brand/README.md](brand/README.md).
