set shell := ["bash", "-uc"]

root := justfile_directory()

default: check

# Opt in to this clone's versioned git hooks. Fresh clones leave
# core.hooksPath unset, so .beads/hooks/ stays inert until a contributor runs
# this. Local config is shared with linked worktrees, and the relative path
# survives moving the clone; `bd hooks install --beads` enables the same hooks
# with an absolute path but also rewrites the tracked shims.
setup-hooks:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    for hook in pre-commit pre-push post-checkout post-merge prepare-commit-msg; do
        if [ ! -x ".beads/hooks/$hook" ]; then
            echo >&2 "setup-hooks: .beads/hooks/$hook is missing or not executable"
            echo >&2 "setup-hooks: check out the branch that ships it, then re-run"
            exit 1
        fi
    done
    root=$(pwd -P)
    current=$(git config --local --get core.hooksPath || true)
    if [ -n "$current" ] && [ "$current" != ".beads/hooks" ]; then
        current_abs=$(cd "$current" 2>/dev/null && pwd -P || true)
        if [ "$current_abs" != "$root/.beads/hooks" ]; then
            echo >&2 "setup-hooks: core.hooksPath already set to '$current'"
            echo >&2 "setup-hooks: refusing to replace it; to use this repo's hooks:"
            echo >&2 "  git config --local core.hooksPath .beads/hooks"
            exit 1
        fi
    fi
    git config --local core.hooksPath .beads/hooks
    echo "setup-hooks: enabled .beads/hooks"
    echo "  pre-commit: format staged files and typecheck"
    echo "  pre-push:   block changed files over the limits in .beads/hooks/pre-push"
    echo "  also runs beads' post-checkout, post-merge, and prepare-commit-msg hooks"
    echo "disable with: git config --local --unset core.hooksPath"

# Give Electron's SUID sandbox helper the root-owned setuid mode Chromium
# requires, so `just dev` can launch in this checkout (Linux). `vp install`
# unpacks the helper with mode 755, and hosts that restrict unprivileged
# user namespaces leave `just dev` no other sandbox to fall back to.
# chown clears the setuid bit, so chmod must come last. Needs sudo.
setup-sandbox:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    p="$(node -p 'path.dirname(require("electron")) + "/chrome-sandbox"')"
    if [ ! -f "$p" ]; then
        echo >&2 "setup-sandbox: $p is missing; run vp install first"
        exit 1
    fi
    if [ "$(stat -c '%u:%a' "$p")" = "0:4755" ]; then
        echo "setup-sandbox: $p is already root-owned 4755"
        exit 0
    fi
    sudo chown root:root "$p"
    sudo chmod 4755 "$p"
    echo "setup-sandbox: set $p to root-owned 4755"

# Regenerate the committed EPUB fixture corpus (tests/fixtures/epub/):
# deterministic source trees + artifacts + manifest. Byte-identical per run.
make-epub-fixtures:
    python3 scripts/make-epub-fixtures.py

# Fetch the PDFium shared library used for PDF cover extraction
# (sidecar/pdfium/, gitignored). Idempotent: skips when already present.
# The pinned build tracks pdfium-render's default bindings (docs/BUILD.md).
fetch-pdfium:
    bash scripts/fetch-pdfium.sh

# Validate the EPUB fixture corpus: determinism, manifest checksums, EPUB
# version identity, malformed markers, and the committed size budget.
check-epub-fixtures:
    python3 scripts/make-epub-fixtures.py --check

# Download the free ebook fixture corpus (tests/fixtures/books/EBooks/, ~11 MB).
# Idempotent: downloads only files missing from or failing the sha256 manifest.
# Not part of `just check`/`just test` — needs network; tests that use the
# corpus skip when it is absent.
fetch-ebooks:
    python3 scripts/fetch-ebook-fixtures.py

# Verify the free ebook corpus against its manifest (no network, no download).
check-ebooks:
    python3 scripts/fetch-ebook-fixtures.py --check

# Per-worktree dev profile: database, settings, and caches live in .build/dev
# instead of the installed app's profile. Sharing them meant `just dev` lost
# the single-instance lock to a running installed ExoShelf (the launch quit
# silently after ~2s) and, when the lock was free, put two processes on one
# SQLite database.
_dev_home := justfile_directory() + "/.build/dev"

# Launch the app in development mode: Vite dev server (hot reload for the
# renderer), the Rust sidecar (debug build), and the Electron shell.
dev: fetch-pdfium
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    # Port probes must try BOTH stacks: Vite binds localhost through
    # getaddrinfo and on IPv6-first machines lands on [::1] only — probing
    # 127.0.0.1 alone then never connects, and the wait loop below spun the
    # full 120x0.5s = 60s before Electron even launched (the reported ~30s
    # "stuck" startup).
    port_open() {
        (exec 3<>/dev/tcp/127.0.0.1/1420) 2>/dev/null && { exec 3>&- 3<&-; return 0; }
        (exec 3<>/dev/tcp/::1/1420) 2>/dev/null && { exec 3>&- 3<&-; return 0; }
        return 1
    }
    # A stale dev server (crashed run, leftover terminal, or a killed
    # agent-driven run) holds the port and Vite would die with a cryptic
    # bind error. Reclaim the port when the holders are this repo's Vite;
    # refuse when anything else owns it.
    if port_open; then
        holders=$(fuser 1420/tcp 2>/dev/null | xargs || true)
        if [ -z "$holders" ]; then
            echo "dev: port 1420 is already in use; stop the other process first." >&2
            exit 1
        fi
        for pid in $holders; do
            if ! ps -ww -o args= -p "$pid" 2>/dev/null | grep -q vite; then
                echo "dev: port 1420 is held by a process that is not this project's dev server:" >&2
                ps -ww -o pid=,args= -p "$pid" >&2 || true
                exit 1
            fi
        done
        echo "dev: reclaiming port 1420 from a stale dev server (pids: ${holders// /, })." >&2
        kill -TERM $holders 2>/dev/null || true
        for _ in $(seq 1 40); do
            port_open || break
            sleep 0.25
        done
        if port_open; then
            kill -KILL $holders 2>/dev/null || true
            for _ in $(seq 1 20); do
                port_open || break
                sleep 0.25
            done
        fi
        if port_open; then
            echo "dev: port 1420 is still in use; stop the holder manually." >&2
            exit 1
        fi
    fi
    cargo build --manifest-path sidecar/Cargo.toml
    node scripts/build-electron.mjs
    mkdir -p "{{_dev_home}}/config" "{{_dev_home}}/data" "{{_dev_home}}/cache"
    # setsid makes Vite a process-group leader: cleanup kills the whole group
    # (pnpm + node + vite), not just the direct PID — descendants survive a
    # plain `kill $pid` and hold port 1420, which is what forced the old
    # `fuser -k 1420/tcp` workaround.
    setsid pnpm --filter frontend dev &
    vite_pid=$!
    cleanup() {
        trap - EXIT INT TERM
        kill -TERM -- -"$vite_pid" 2>/dev/null || true
        # Bounded wait for the group to die, then escalate: the port must be
        # released by the time this recipe exits, on Electron exit, Ctrl+C,
        # or external termination alike.
        for _ in $(seq 1 20); do
            kill -0 -- -"$vite_pid" 2>/dev/null || return 0
            sleep 0.1
        done
        kill -KILL -- -"$vite_pid" 2>/dev/null || true
        wait "$vite_pid" 2>/dev/null || true
    }
    trap cleanup EXIT
    trap 'cleanup; exit 130' INT TERM
    # Wait for the Vite server (port 1420, strictPort) before opening the shell.
    for _ in $(seq 1 120); do
        if port_open; then
            break
        fi
        sleep 0.5
    done
    XDG_CONFIG_HOME="{{_dev_home}}/config" \
    XDG_DATA_HOME="{{_dev_home}}/data" \
    XDG_CACHE_HOME="{{_dev_home}}/cache" \
    VITE_DEV_SERVER_URL=http://localhost:1420 pnpm exec electron .

# GNU timeout is the last-resort hang guard for test commands (linux only:
# macOS lacks coreutils' timeout). Healthy runs finish in a fraction of
# these bounds; a wedged run is killed instead of blocking development.
_test_timeout := if os() == "linux" { "timeout --kill-after=15 900" } else { "" }

# Build the release sidecar + document worker against the pinned glibc
# floor (ubuntu:22.04, glibc 2.35) in a container, so the packaged app runs
# on distros older than the build host (docs/BUILD.md). Requires docker or
# podman; set EXOSHELF_SIDECAR_HOST_BUILD=1 to force a non-portable host
# build for a quick local check.
sidecar-release:
    bash scripts/build-sidecar-release.sh

# Build everything the packaged app needs: renderer bundle, Electron
# main/preload bundles, and the release sidecar binary (portable glibc
# floor via `just sidecar-release`).
build: fetch-pdfium
    vp run frontend:build
    node scripts/build-electron.mjs
    just sidecar-release

# Package the distributable Linux bundles. electron-builder
# (electron-builder.yml) packs the `just build` artifacts into deb, pacman
# and AppImage (docs/RELEASE.md); a target list argument narrows the run
# (e.g. `just package deb`). The Flatpak target rebuilds the app from
# source inside the flatpak sandbox instead (scripts/package-flatpak.sh,
# ADR 0021), so it consumes no `just build` artifacts and skips the
# electron-builder run entirely. The pacman target needs bsdtar and zstd
# (libarchive-tools and zstd on Debian/Ubuntu); the AppImage target needs
# objcopy (binutils) and zsyncmake (zsync); the Flatpak target needs
# flatpak + flatpak-builder + the source generators (docs/BUILD.md "Flatpak
# packaging").
# `--publish never`: this recipe only builds artifacts — electron-builder 26
# otherwise publishes implicitly on CI push builds (which needs GH_TOKEN);
# release.yml cuts the release itself via `gh release create`.
package TARGETS="deb pacman AppImage":
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    eb_targets=""
    want_flatpak=false
    for target in {{TARGETS}}; do
        case "$target" in
            deb|pacman|AppImage) eb_targets="$eb_targets $target" ;;
            Flatpak) want_flatpak=true ;;
            *)
                echo "package: unknown target '$target' (deb, pacman, AppImage, Flatpak)" >&2
                exit 1
                ;;
        esac
    done
    if [ -n "$eb_targets" ]; then
        just build
        # shellcheck disable=SC2086
        pnpm exec electron-builder --linux $eb_targets --publish never
        # Embedded AppImageUpdate info + .zsync (docs/RELEASE.md "AppImage
        # specifics"): electron-builder 26 dropped the updateInformation
        # option, so the embedding post-processes the finished AppImage.
        case "$eb_targets" in
            *AppImage*) bash scripts/embed-appimage-update-info.sh ;;
        esac
    fi
    if [ "$want_flatpak" = true ]; then
        bash scripts/package-flatpak.sh
    fi

# Packaging regression gate (docs/RELEASE.md): verifies the deb built by
# `just package` — control metadata, payload (Electron + sidecar + PDFium),
# desktop entry, and hicolor icons.
check-deb:
    bash scripts/check-deb.sh

# Arch packaging gate: verifies the pacman bundle built by `just package` —
# .PKGINFO metadata and dependencies, payload (Electron + sidecar + PDFium),
# desktop entry, and hicolor icons. Needs bsdtar (libarchive-tools).
check-pacman:
    bash scripts/check-pacman.sh

# Arch dependency-resolution gate: resolves the package transaction inside a
# current Arch container, so a dependency Arch removed from its repositories
# fails before release. Needs docker or podman.
check-pacman-arch:
    bash scripts/check-pacman-arch.sh

# AppImage packaging gate (docs/RELEASE.md "AppImage specifics"): pins the
# static type2-runtime, verifies the payload, and self-mounts the image when
# the host can mount.
check-appimage:
    bash scripts/check-appimage.sh

# Regenerate the Flathub manifest's generated source JSONs
# (packaging/flatpak/{generated,cargo}-sources.json) from the lockfiles of
# SOURCE_ROOT (default: this checkout). The committed files must match the
# release tag the manifest pins: regenerate on the release commit before
# bumping the tag in the manifest (packaging/flatpak/README.md). Needs
# flatpak-node-generator (uv tool install, exact pin in the script) and uv.
flatpak-gen-sources SOURCE_ROOT="{{root}}":
    bash scripts/gen-flatpak-sources.sh "{{SOURCE_ROOT}}"

# Flatpak packaging gate (docs/RELEASE.md "Flatpak specifics"): installs
# the bundle built by `just package Flatpak` into a throwaway flatpak user
# installation and boot-probes it under Xvfb with the exoshelf:// probe
# (the tuxbooks-0f36.5 pattern). Needs flatpak + xvfb.
check-flatpak:
    bash scripts/check-flatpak.sh

# Flatpak manifest gate, the PR-job slice of check-flatpak: the heavy
# flatpak-builder build is release-only, so pull requests validate the
# recipe instead — the manifest parses with the real builder, pins
# package.json's version, and the source generators produce byte-identical
# JSONs at the pinned commit across two runs.
check-flatpak-manifest:
    bash scripts/check-flatpak-manifest.sh

# Build the classic-confinement snap (bd tuxbooks-6g1): snapcraft packs
# electron-builder's linux-unpacked tree per snap/snapcraft.yaml on this host
# (`snapcraft pack --destructive-mode`; the dump part stages prebuilt files
# only, no managed instance). Builds the tree first when absent — AppImage is
# the lightest `just package` target that yields dist-packages/linux-unpacked.
# Packs whatever linux-unpacked currently holds; delete it to force a rebuild.
# Needs snapcraft + podman (`just build`'s glibc-floor container step; CI sets
# EXOSHELF_SIDECAR_CACHE=gha there).
#
# craft-application refuses a destructive build when the host release differs
# from build-base core24 (any Ubuntu host newer or older than 24.04), so the
# pack retries inside an ubuntu:24.04 container (podman or docker, like
# `just sidecar-release`) running the same snapcraft 9.2.2 against the project
# bind-mounted at /project. A 24.04 host (the CI runner) never takes that
# path. The parts/prime/stage state dirs are disposable for a dump part and
# are removed after packing so the checkout stays clean.
snap:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    if [ ! -x dist-packages/linux-unpacked/exoshelf ]; then
        echo "snap: dist-packages/linux-unpacked is missing; building it first (just build + just package AppImage)"
        just build
        just package "AppImage"
    fi
    pack_log="$(mktemp)"
    # Attempt 1: the host snapcraft, unprivileged. On an ubuntu:24.04 host
    # (the CI runner) it accepts the core24 build-base but then needs root
    # to install the base snaps into the lifecycle through snapd and dies
    # with "Error installing snap 'bare'": the sudo retry below is the
    # supported path there (the runner ships snapd with passwordless sudo).
    # On any other host snapcraft refuses core24 outright with "cannot be
    # performed on this" and the container path takes over, without a sudo
    # prompt.
    if snapcraft pack --destructive-mode --output dist-packages/ 2>&1 | tee "$pack_log"; then
        :
    elif grep -q "cannot be performed on this" "$pack_log"; then
        engine="$(command -v podman || command -v docker || true)"
        if [ -z "$engine" ]; then
            echo >&2 "snap: this host cannot build core24 snaps destructively and no podman or docker was found"
            echo >&2 "snap: install podman (or docker), or run on an ubuntu:24.04 host"
            exit 1
        fi
        echo "snap: host release differs from build-base core24; packing in an ubuntu:24.04 container"
        # The Dockerfile lines go through printf (one quoted arg per line): a
        # heredoc cannot work inside a just recipe, whose lines must stay
        # indented. Pinned to the snapcraft 9.2.2 tag the host snap ships.
        printf '%s\n' \
            'FROM ubuntu:24.04' \
            'ENV DEBIAN_FRONTEND=noninteractive' \
            'RUN apt-get update \' \
            ' && apt-get install -y --no-install-recommends python3 python3-venv python3-pip python3-apt git ca-certificates squashfs-tools snapd jq \' \
            ' && rm -rf /var/lib/apt/lists/* \' \
            ' && python3 -m venv --system-site-packages /opt/venv \' \
            ' && /opt/venv/bin/pip install --no-input "snapcraft @ git+https://github.com/canonical/snapcraft.git@9.2.2"' \
            'ENV PATH=/opt/venv/bin:$PATH' \
            | "$engine" build -q -t exoshelf-snapcraft:24.04 -
        "$engine" run --rm -v "$PWD":/project -w /project \
            exoshelf-snapcraft:24.04 \
            snapcraft pack --destructive-mode --output dist-packages/
    elif grep -q "Error installing snap" "$pack_log" && command -v sudo >/dev/null 2>&1; then
        echo "snap: base-snap install failed without root; retrying with sudo (the destructive pack installs base snaps through snapd)"
        sudo snapcraft pack --destructive-mode --output dist-packages/
    else
        echo "snap: snapcraft pack failed (log below)" >&2
        cat "$pack_log" >&2
        exit 1
    fi
    rm -f "$pack_log"
    # The sudo retry's lifecycle dirs (parts/prime/stage) are root-owned:
    # plain rm covers the container path (rootless engines map the files to
    # the invoking user), sudo covers the runner path.
    rm -rf parts prime stage 2>/dev/null || sudo rm -rf parts prime stage

# Snap packaging gate: verifies the packed classic snap the way check-deb.sh
# verifies the deb — exact version match against package.json (both the
# filename and meta/snap.yaml, so adopt-info can't drift), classic/stable
# metadata, the payload (chrome-sandbox with its stored setuid bit, sidecar +
# document worker + PDFium, window icon), the desktop entry, and the glibc
# floor. All unprivileged (docs/RELEASE.md).
check-snap:
    bash scripts/check-snap.sh

# Sideload the packed snap and boot-probe it (docs/RELEASE.md packaged
# probe). The only packaging recipe that needs root — run it yourself in your
# own terminal, never from `just snap` or any gate. Installs with
# `--dangerous --classic`, then runs EXOSHELF_BOOT_PROBE=1 against the
# installed snap under a scratch profile (TEST_DATABASE_PATH /
# TEST_LIBRARY_PATH / XDG_CONFIG_HOME, like the E2E harness). The probe runs
# as the invoking user because Chromium refuses to run as root without
# --no-sandbox, which this packaging never passes; Xvfb keeps it headless the
# same way the E2E recipes are (a Wayland desktop's compositor socket would
# leak in through XDG_RUNTIME_DIR otherwise).
snap-install:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    fail() {
        echo >&2 "snap-install: FAIL: $*"
        exit 1
    }
    shopt -s nullglob
    snaps=(dist-packages/exoshelf_*.snap)
    shopt -u nullglob
    if [ "${#snaps[@]}" -ne 1 ]; then
        fail "expected exactly one dist-packages/exoshelf_*.snap, found ${#snaps[@]}; run just snap first"
    fi
    if snap list exoshelf >/dev/null 2>&1; then
        fail "exoshelf is already installed; remove it first (sudo snap remove exoshelf) so the probe tests the freshly packed snap"
    fi
    if ! command -v xvfb-run >/dev/null 2>&1; then
        fail "xvfb-run is required for the headless boot probe (install the xvfb package; see docs/TESTING.md)"
    fi
    echo "snap-install: installing ${snaps[0]} (sudo)"
    sudo snap install --dangerous --classic "${snaps[0]}"
    probe_home="$(mktemp -d /tmp/exoshelf-snap-probe.XXXXXX)"
    trap 'rm -rf "$probe_home"' EXIT
    mkdir -p "$probe_home/config" "$probe_home/library"
    probe_log="$probe_home/probe.log"
    echo "snap-install: boot-probing the installed snap (180s bound; the probe does not exit on its own)"
    set +e
    timeout --kill-after=15 180 env -u WAYLAND_DISPLAY ELECTRON_OZONE_PLATFORM_HINT=x11 \
        xvfb-run --auto-servernum env \
        EXOSHELF_BOOT_PROBE=1 \
        TEST_DATABASE_PATH="$probe_home/catalog.db" \
        TEST_LIBRARY_PATH="$probe_home/library" \
        XDG_CONFIG_HOME="$probe_home/config" \
        snap run exoshelf >"$probe_log" 2>&1
    set -e
    cat "$probe_log"
    grep -q '\[boot\] renderer mounted' "$probe_log" ||
        fail "the installed snap did not mount the app shell (probe log above)"
    grep -q '\[boot\] exoshelf://book/1 ->' "$probe_log" ||
        fail "the installed snap did not answer the exoshelf:// probe (probe log above)"
    echo "snap-install: OK (renderer mounted, exoshelf:// probe answered)"
    echo "snap-install: try it: snap run exoshelf"
    echo "snap-install: remove it: sudo snap remove exoshelf"

# Pack the strict-confinement experiment snap (bd tuxbooks-6g1.7) from the
# same linux-unpacked byproduct the classic snap dumps. snapcraft discovers
# exactly one recipe per project root, so the strict recipe lives in its own
# project directory (snap-strict/snap/snapcraft.yaml) and this recipe runs
# with cwd = snap-strict/: craft-parts resolves the recipe's relative source
# (../dist-packages/linux-unpacked) against the CWD, so the same recipe path
# works on the host and inside the container fallback below. Same
# 24.04-vs-host dance as `snap` (craft-application refuses destructive
# core24 off a 24.04 host; the container pins snapcraft 9.2.2), except the
# container mounts the repository root so both ../dist-packages hops - the
# dump source and the pack output - stay inside the mount.
snap-strict:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    if [ ! -x dist-packages/linux-unpacked/exoshelf ]; then
        echo "snap-strict: dist-packages/linux-unpacked is missing; building it first (just build + just package AppImage)"
        just build
        just package "AppImage"
    fi
    cd snap-strict
    pack_log="$(mktemp)"
    # snapcraft refuses an --output outside the project tree ("Cannot create
    # packages outside of the project tree"), so the pack lands here in
    # snap-strict/ and the artifact moves into dist-packages/ afterwards.
    if snapcraft pack --destructive-mode 2>&1 | tee "$pack_log"; then
        :
    elif grep -q "cannot be performed on this" "$pack_log"; then
        engine="$(command -v podman || command -v docker || true)"
        if [ -z "$engine" ]; then
            echo >&2 "snap-strict: this host cannot build core24 snaps destructively and no podman or docker was found"
            echo >&2 "snap-strict: install podman (or docker), or run on an ubuntu:24.04 host"
            exit 1
        fi
        echo "snap-strict: host release differs from build-base core24; packing in an ubuntu:24.04 container"
        # A separate tag from `snap`'s image (exoshelf-snapcraft:24.04) so
        # the two Dockerfile definitions never fight over one tag. This
        # variant adds the linters' tools — patchelf (classic linter) and
        # binutils' strip/objdump (library linter) — which the metadata
        # linter needs once a recipe carries stage-packages, and which the
        # classic image, staging nothing, does not install. Same pinned
        # snapcraft 9.2.2; the mount is the repository root and the workdir
        # the project directory, so the recipe's ../dist-packages source and
        # the ../dist-packages output both resolve inside the mount.
        printf '%s\n' \
            'FROM ubuntu:24.04' \
            'ENV DEBIAN_FRONTEND=noninteractive' \
            'RUN apt-get update \' \
            ' && apt-get install -y --no-install-recommends python3 python3-venv python3-pip python3-apt git ca-certificates squashfs-tools snapd jq binutils patchelf \' \
            ' && rm -rf /var/lib/apt/lists/* \' \
            ' && python3 -m venv --system-site-packages /opt/venv \' \
            ' && /opt/venv/bin/pip install --no-input "snapcraft @ git+https://github.com/canonical/snapcraft.git@9.2.2"' \
            'ENV PATH=/opt/venv/bin:$PATH' \
            | "$engine" build -q -t exoshelf-snapcraft-strict:24.04 -
        "$engine" run --rm -v "$(cd .. && pwd)":/repo -w /repo/snap-strict \
            exoshelf-snapcraft-strict:24.04 \
            snapcraft pack --destructive-mode
    elif grep -q "Error installing snap" "$pack_log" && command -v sudo >/dev/null 2>&1; then
        echo "snap-strict: base-snap install failed without root; retrying with sudo (the destructive pack installs base snaps through snapd)"
        sudo snapcraft pack --destructive-mode
    else
        echo "snap-strict: snapcraft pack failed (log below)" >&2
        cat "$pack_log" >&2
        exit 1
    fi
    rm -f "$pack_log"
    # Move the packed snap next to the other artifacts (the gate and the
    # sideload probe read dist-packages/). sudo covers the root-owned file
    # the sudo retry path leaves behind.
    mv -f exoshelf-strict_*.snap ../dist-packages/ 2>/dev/null ||
        sudo mv -f exoshelf-strict_*.snap ../dist-packages/
    # The sudo retry's lifecycle dirs (parts/prime/stage) are root-owned:
    # plain rm covers the container path (rootless engines map the files to
    # the invoking user), sudo covers the runner path. They land in
    # snap-strict/ (the project directory), not the checkout root.
    rm -rf parts prime stage 2>/dev/null || sudo rm -rf parts prime stage

# Strict snap packaging gate: the mirror image of check-snap. Where classic
# asserts chrome-sandbox's setuid bit, this asserts the opposite world -
# strict bans setuid, so the payload must carry NO privilege-carrying file
# and NO chrome-sandbox at all (a present-but-misconfigured helper makes
# Chromium refuse to start outright instead of falling back to user
# namespaces). Also verifies the exoshelf-strict identity, strict/stable
# metadata, the Electron payload (sidecar + document worker + PDFium), the
# desktop entry + icon, and the package.json version. All unprivileged:
# `unsquashfs -ll` shows the permissions AS STORED in the image.
check-snap-strict:
    bash scripts/check-snap-strict.sh

# Sideload the packed strict snap and boot-probe it (bd tuxbooks-6g1.7,
# sandbox-or-stop). User-run like `snap-install` because it needs sudo.
# Installs with --dangerous (no --classic: this snap is strict), then runs
# the same EXOSHELF_BOOT_PROBE=1 harness under Xvfb. Two strict-specific
# differences from `snap-install`:
#   - the scratch profile must live inside the snap's own writable data dir
#     (~/snap/exoshelf-strict/common/...): snapd remaps $HOME for strict
#     snaps and gives them a private /tmp, so the classic probe's /tmp
#     scratch is invisible to the confined app, and TEST_* paths outside the
#     snap data dirs would be denied;
#   - booting IS the sandbox test: the payload has no chrome-sandbox and the
#     app is never launched with --no-sandbox, so Chromium aborts at boot
#     unless unprivileged user namespaces work under the strict profile. The
#     probe greps for the abort signatures to make a near-miss loud, and a
#     green run means the renderer sandbox survived strict.
snap-install-strict:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    fail() {
        echo >&2 "snap-install-strict: FAIL: $*"
        exit 1
    }
    shopt -s nullglob
    snaps=(dist-packages/exoshelf-strict_*.snap)
    shopt -u nullglob
    if [ "${#snaps[@]}" -ne 1 ]; then
        fail "expected exactly one dist-packages/exoshelf-strict_*.snap, found ${#snaps[@]}; run just snap-strict first"
    fi
    if snap list exoshelf-strict >/dev/null 2>&1; then
        fail "exoshelf-strict is already installed; remove it first (sudo snap remove exoshelf-strict) so the probe tests the freshly packed snap"
    fi
    if ! command -v xvfb-run >/dev/null 2>&1; then
        fail "xvfb-run is required for the headless boot probe (install the xvfb package; see docs/TESTING.md)"
    fi
    echo "snap-install-strict: installing ${snaps[0]} (sudo)"
    sudo snap install --dangerous "${snaps[0]}"
    # The scratch profile lives inside the snap's own writable data dir (see
    # above): snapd remaps $HOME and the snap sees a private /tmp, so the
    # classic probe's /tmp scratch is invisible to the confined app. Start
    # fresh, and clean up on exit like `snap-install` does.
    probe_root="$HOME/snap/exoshelf-strict/common/probe"
    rm -rf "$probe_root"
    mkdir -p "$probe_root/config" "$probe_root/library"
    trap 'rm -rf "$probe_root"' EXIT
    probe_log="$probe_root/probe.log"
    echo "snap-install-strict: boot-probing the installed snap (180s bound; the probe does not exit on its own)"
    set +e
    timeout --kill-after=15 180 env -u WAYLAND_DISPLAY ELECTRON_OZONE_PLATFORM_HINT=x11 \
        xvfb-run --auto-servernum env \
        EXOSHELF_BOOT_PROBE=1 \
        TEST_DATABASE_PATH="$probe_root/catalog.db" \
        TEST_LIBRARY_PATH="$probe_root/library" \
        XDG_CONFIG_HOME="$probe_root/config" \
        snap run exoshelf-strict >"$probe_log" 2>&1
    set -e
    cat "$probe_log"
    grep -q '\[boot\] renderer mounted' "$probe_log" ||
        fail "the installed snap did not mount the app shell (probe log above)"
    grep -q '\[boot\] exoshelf://book/1 ->' "$probe_log" ||
        fail "the installed snap did not answer the exoshelf:// probe (probe log above)"
    if grep -qE 'SUID sandbox|Failed to move to new namespace|--no-sandbox' "$probe_log"; then
        fail "the boot needed a sandbox fallback (SUID helper, namespace failure, or --no-sandbox): sandbox-or-stop says this experiment stops (bd tuxbooks-6g1.7)"
    fi
    echo "snap-install-strict: OK (renderer mounted, exoshelf:// probe answered, no sandbox fallback)"
    echo "snap-install-strict: try it: snap run exoshelf-strict"
    echo "snap-install-strict: remove it: sudo snap remove exoshelf-strict"

# Draft the next release's GitHub notes into docs/release-notes/vX.Y.Z.md
# (docs/RELEASE.md "Cutting a release"): groups the user-facing commits
# since the last tag into New / Changed / Fixed, plus the install and
# full-changelog blocks. Polish the draft and commit it with the version
# bump — the release workflow publishes exactly that file and refuses to
# release without it. Extra arguments pass through to the script, e.g.
# `just release-notes 0.1.1 --force` discards a polished draft.
release-notes VERSION *FLAGS:
    bash scripts/release-notes.sh {{VERSION}} {{FLAGS}}

# Dependency audits (issue #89, S-2): the npm gate (untriaged high/critical
# advisories fail) plus RustSec cargo-audit over the sidecar and fuzz
# lockfiles. Networked. CI runs the same gates (.github/workflows/audit.yml,
# weekly sweep included); triage policy: docs/SUPPLY_CHAIN.md.
audit:
    node scripts/npm-audit-gate.mjs
    bash scripts/install-cargo-audit.sh
    cd sidecar && ../.build/bin/cargo-audit audit
    cd sidecar && ../.build/bin/cargo-audit audit --file fuzz/Cargo.lock

# Offline supply-chain gate (issue #89): the repo-side wiring the networked
# audits cannot see — maturity floor, build-script allowlist, audit/SBOM
# workflow wiring, pinned fuzz toolchain. Part of `just check` and of the
# CI npm-audit job.
check-supply-chain:
    node scripts/supply-chain-gate.mjs

# Per-file explanatory comment budget (tuxbooks-hxl): 10 lines per Rust or
# TypeScript file. `just check` compares the working tree with origin/main, so
# a legacy over-budget file may not grow; new files start at the cap.
check-comments:
    node scripts/comment-budget-gate.mjs --self-test
    node scripts/comment-budget-gate.mjs --base origin/main

# Repo-wide comment budget report for burn-down. Informational, never a gate.
comment-report:
    node scripts/comment-budget-gate.mjs --all --report

# Explain the counted and exempt comment lines in one file.
comment-explain FILE:
    node scripts/comment-budget-gate.mjs --explain {{FILE}}

# CycloneDX SBOM over the npm and Rust trees (issue #89, S-4), written to
# dist-packages/SBOM-exoshelf-<version>.cdx.json. Release builds publish it
# next to SHA256SUMS.txt (docs/RELEASE.md).
sbom:
    node scripts/generate-sbom.mjs

# Unit tests: rust + frontend, concurrently (different toolchains — cargo
# and node never contend). fetch-pdfium first so PDF cover tests exercise a
# real render, not a skip.
test: test-parallel

test-rust: fetch-pdfium
    {{_test_timeout}} cargo test --manifest-path sidecar/Cargo.toml

# Frontend unit tests, through the cached Vite Task (frontend:test in the
# root vite.config.ts): --coverage binds the docs/COVERAGE.md floors. The
# 15 s per-test timeout lives in frontend/vite.config.ts so this task and
# CI's coverage job (vp test directly, not this task) agree — instrumented
# render-heavy cases pass standalone at 5 s but need headroom under this
# recipe's parallel load (rust + lint + tsc alongside). --maxWorkers=6
# caps vitest's CPU appetite so the concurrent rust stream keeps cores (the
# deadline-sensitive worker test flakes without it, bd tuxbooks-6r2); the
# cap costs no wall time on a 16-core box. Unchanged inputs replay from the
# task cache (node_modules/.vite/task-cache); `vp run --no-cache
# frontend:test` forces a real run.
test-frontend:
    {{_test_timeout}} vp run frontend:test

test-parallel:
    bash scripts/run-parallel.sh \
        'rust: just test-rust' \
        'frontend: just test-frontend'

# Build the app the E2E suite runs against: renderer bundle, Electron
# main/preload bundles, and the debug sidecar. The Electron harness needs
# no special frontend build (the old VITE_WDIO flag died with Tauri).
build-debug:
    vp run frontend:build
    node scripts/build-electron.mjs
    cargo build --manifest-path sidecar/Cargo.toml

# E2E runs the real Electron app against Playwright (Playwright's Electron
# launcher spawns the local electron binary pointed at the built main
# bundle). Headless by default: on Linux each phase runs under a private
# Xvfb. Unsetting WAYLAND_DISPLAY alone is NOT enough on Wayland desktops —
# Chromium still finds the compositor socket in XDG_RUNTIME_DIR — so
# ELECTRON_OZONE_PLATFORM_HINT=x11 pins the app to the virtual X display
# (the launch fixture additionally passes --ozone-platform=x11). timeout is
# the last-resort guard so an agent invocation always terminates; E2E_XVFB
# marks the watchdog to sweep the phase's private Xvfb if teardown is killed.
_e2e_timeout := if os() == "linux" { "timeout --kill-after=15 600" } else { "" }
_x11 := if os() == "linux" { "env -u WAYLAND_DISPLAY ELECTRON_OZONE_PLATFORM_HINT=x11" } else { "" }
_headless := if os() == "linux" { _x11 + " E2E_XVFB=1 xvfb-run --auto-servernum" } else { "" }

test-e2e: build-debug
    just test-e2e-empty
    just test-e2e-shell
    just test-e2e-gpu
    just test-e2e-collections
    just test-e2e-security
    just test-e2e-seeded
    just test-e2e-regressions

test-e2e-empty:
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=empty E2E_SEED_LIBRARY= pnpm --filter e2e test:empty

# Desktop-shell suite: native window lifecycle, branding, and the
# repeated-launch policy. A
# 1920x1080 virtual screen gives the default 1280x820 window real centering
# headroom (xvfb-run's 1280x1024 default would hug the left/right edges).
# True maximize/restore needs a window manager — bare Xvfb has none, so
# those scenarios skip here and run under test-e2e-headed-shell.
_shell_headless := _x11 + " E2E_XVFB=1 xvfb-run --auto-servernum --server-args='-screen 0 1920x1080x24'"

test-e2e-shell: build-debug
    {{_shell_headless}} {{_e2e_timeout}} env E2E_PHASE=shell E2E_SEED_LIBRARY= pnpm --filter e2e test:shell

# Same suite on the real desktop (the developer's WM participates): the
# maximize/restore/resize scenarios run for real instead of skipping.
test-e2e-headed-shell: build-debug
    {{_x11}} {{_e2e_timeout}} env E2E_PHASE=shell E2E_SEED_LIBRARY= pnpm --filter e2e test:shell

test-e2e-seeded:
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=seeded E2E_SEED_LIBRARY=1 pnpm --filter e2e test:seeded

# Reader-regression corpus (licensed-corpus survey): the five seeded books
# plus the committed real-world-shape miniatures the regression spec needs.
test-e2e-regressions: build-debug
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=regressions E2E_SEED_LIBRARY=1 pnpm --filter e2e test:regressions

# GPU-crash fallback policy (issue #13): the app boots
# software-rendered when a previous session recorded repeated GPU-process
# crashes, reading keeps working in that mode, and a stable session clears
# the fallback again. Own phase because the scenarios relaunch the app with
# different marker states. Seeded: the degraded-mode test opens the PDF.
test-e2e-gpu: build-debug
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=gpu E2E_SEED_LIBRARY=1 pnpm --filter e2e test:gpu

# Collections redesign journey: create, pin/unpin, drag reorder within and
# across the Pinned/Unpinned boundary, multi-select and union title, Added to
# collection sorting, rename, confirmed delete, command-palette selection, and
# a real app restart that proves the per-device pin order persists. Own phase
# because the restart closes and relaunches the worker's app.
test-e2e-collections: build-debug
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=collections E2E_SEED_LIBRARY=1 pnpm --filter e2e test:collections

# EPUB content fencing smoke (issue #82): runtime-generated hostile EPUBs
# in an otherwise empty scratch library — a scripted book fails to open,
# an opened book's frames are sanitized, CSP-fenced, and request-silent.
# Own phase so the hostile books never pollute the seeded suites' counts.
test-e2e-security: build-debug
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=security E2E_SEED_LIBRARY= pnpm --filter e2e test:security

# High-DPI configuration (docs/PERFORMANCE.md reference conditions name dpr
# 2.0): the seeded reader scenarios against an app forced to
# devicePixelRatio 2 via E2E_DEVICE_SCALE_FACTOR → --force-device-scale-factor.
test-e2e-hidpi: build-debug
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=hidpi E2E_SEED_LIBRARY=1 E2E_DEVICE_SCALE_FACTOR=2 pnpm --filter e2e test:hidpi

# Thumb-drag geometry capture (issue tuxbooks-x27.4): drives a real native
# scrollbar thumb drag through trusted input over the committed mixed-size
# fixture and records scroll-height events, thumb-versus-cursor error, and
# re-anchor firings. Opt-in evidence for the thumb fix (tuxbooks-x27.5),
# never CI and never part of `just test-e2e`; the report lands in
# artifacts/e2e/<runId>/thumb-drag-capture.json.
# The shell screen (1920x1080, not the 1280x1024 xvfb-run default) leaves
# headroom for the capture's requested 1600x1000 window.
test-e2e-capture: build-debug
    {{_shell_headless}} {{_e2e_timeout}} env E2E_PHASE=capture E2E_SEED_LIBRARY=1 pnpm --filter e2e test:capture

# Production-form build: same renderer/Electron bundles, but the RELEASE
# sidecar binary through EXOSHELF_SIDECAR (the packaged-app resource
# resolution path; see docs/RELEASE.md for packaging).
# just does not interpolate {{root}} inside variable assignments — build the
# path with string concatenation so the override is a real binary path.
_release_sidecar := justfile_directory() + "/sidecar/target/release/exoshelf"

test-e2e-release: build-debug
    cargo build --manifest-path sidecar/Cargo.toml --release
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=empty E2E_SEED_LIBRARY= EXOSHELF_SIDECAR={{_release_sidecar}} pnpm --filter e2e test:empty
    {{_headless}} {{_e2e_timeout}} env E2E_PHASE=seeded E2E_SEED_LIBRARY=1 EXOSHELF_SIDECAR={{_release_sidecar}} pnpm --filter e2e test:seeded

# Same suites on the developer's real display, for visual debugging.
test-e2e-headed: build-debug
    just test-e2e-headed-empty
    just test-e2e-headed-seeded

test-e2e-headed-empty:
    {{_x11}} env E2E_PHASE=empty E2E_SEED_LIBRARY= pnpm --filter e2e test:empty

test-e2e-headed-seeded:
    {{_x11}} env E2E_PHASE=seeded E2E_SEED_LIBRARY=1 pnpm --filter e2e test:seeded

# Reader performance benchmark (docs/PERFORMANCE.md "How to measure"):
# MEASURES pdf render→blit, rapid-scroll and native far-thumb drag states +
# stop-to-sharp, and epub scrolled-flow latency on the real-book Agents
# fixtures, starting mid-book, with the window MAXIMIZED on the real display
# (explicit WxH argument overrides). FAR_DRAG_BOOK_TITLE selects the far-drag
# capture's PDF (GeoTopo by default). Asserts only the deterministic budgets
# (PERF-1/3/4) and writes artifacts/e2e/<runId>/bench-results.json per
# scenario, so a late failure keeps the earlier results.
# HEADED and opt-in — never Xvfb, never CI (timing assertions are excluded
# from CI by policy).
_bench_timeout := if os() == "linux" { "timeout --kill-after=15 900" } else { "" }

bench-reader WINDOW_SIZE="": build-debug
    {{_bench_timeout}} env E2E_PHASE=bench E2E_SEED_LIBRARY= BENCH_WINDOW_SIZE="{{WINDOW_SIZE}}" pnpm --filter e2e test:bench

# All Books Grid performance benchmark against 10,000 generated books. E2E
# setup writes the corpus under the gitignored .build directory and the spec
# imports it through the real bulk-import path. HEADED and opt-in: never part
# of test-e2e or CI. Set BENCH_ENFORCE_P95_MS to turn the measured p95 into a
# local pass/fail gate.
bench-library WINDOW_SIZE="": build-debug
    {{_bench_timeout}} env E2E_PHASE=bench-library E2E_SEED_LIBRARY= BENCH_WINDOW_SIZE="{{WINDOW_SIZE}}" pnpm --filter e2e test:bench-library

# Scrollbar thumb-drag regression loop on a 10,000-book library
# (tuxbooks-y9s): grabs the Grid's real native thumb through trusted input
# and asserts it stays under the held cursor through a full-track drag.
# Opt-in under Xvfb — never part of test-e2e or CI. E2E_PHASE=library-thumb
# generates the loop's cover-less corpus (same card geometry, a third of
# the sidecar import cost keeps the loop quick); WINDOW_SIZE
# pins the track geometry, default 1600x1000. The fix under test is
# renderer code, so the RELEASE sidecar stays valid across loop
# iterations.
test-e2e-library-thumb WINDOW_SIZE="1600x1000": build-debug
    cargo build --manifest-path sidecar/Cargo.toml --release
    {{_shell_headless}} {{_bench_timeout}} env E2E_PHASE=library-thumb E2E_SEED_LIBRARY= BENCH_WINDOW_SIZE="{{WINDOW_SIZE}}" EXOSHELF_SIDECAR={{_release_sidecar}} pnpm --filter e2e test:library-thumb

# Opt-in large fixture tiers (docs/TESTING.md). Never invoked by `just test`,
# `just check`, or normal CI: the default suite is fully self-contained.

# Fetch extended/conformance EPUB datasets declared in
# tests/fixtures/epub/fixtures.toml into .build/fixtures/epub/ (cached,
# checksum-verified). Downloads once, never per test run.
fetch-epub-extended:
    python3 scripts/fetch-epub-extended.py

# Tier B: run the real-world corpus through the parser. Requires a prior
# `just fetch-epub-extended`; skips with a notice when nothing is fetched.
test-epub-extended:
    {{_test_timeout}} cargo test --manifest-path sidecar/Cargo.toml --test extended_epub extended::

# Tier C: run the external W3C conformance corpus. Same opt-in contract.
test-epub-conformance:
    {{_test_timeout}} cargo test --manifest-path sidecar/Cargo.toml --test extended_epub conformance::

lint: lint-rust lint-frontend lint-electron lint-workflows

lint-rust:
    cargo clippy --manifest-path sidecar/Cargo.toml --all-targets --all-features -- -D warnings

lint-frontend:
    pnpm --filter frontend lint

lint-electron:
    node scripts/build-electron.mjs >/dev/null
    pnpm exec tsc -p electron --noEmit

# Lint GitHub Actions workflows (expressions, references, run: shell).
# Downloads the pinned binary on first use (scripts/install-actionlint.sh),
# then runs offline from .build/bin/.
lint-workflows:
    bash scripts/install-actionlint.sh
    .build/bin/actionlint

format:
    cargo fmt --manifest-path sidecar/Cargo.toml
    pnpm format

format-check: format-check-rust format-check-frontend

format-check-rust:
    cargo fmt --manifest-path sidecar/Cargo.toml --check

format-check-frontend:
    pnpm format:check

typecheck:
    pnpm --filter frontend typecheck
    pnpm exec tsc -p electron --noEmit
    pnpm exec tsc -p tsconfig.json --noEmit
    pnpm --filter e2e exec tsc -p . --noEmit

# Full local validation. The streams are independent toolchains, so they run
# concurrently (wall time = the slowest stream, usually rust). Cargo work
# stays in one stream: parallel cargo commands would just block each other
# on the target-dir file lock.
check:
    bash scripts/run-parallel.sh \
        'rust: just format-check-rust && just lint-rust && just test-rust' \
        'frontend-test: just test-frontend' \
        'frontend-lint: just lint-frontend' \
        'frontend-types: just typecheck' \
        'format: just format-check-frontend' \
        'fixtures: just check-epub-fixtures' \
        'supply-chain: just check-supply-chain' \
        'comments: just check-comments' \
        'workflows: just lint-workflows'
    @echo "check: OK"

# Coverage gate (docs/COVERAGE.md). Frontend thresholds are enforced by
# every `just check`/`just test` run (test-frontend passes --coverage)
# and by CI's coverage job; this recipe adds the Rust instrumented run
# (slow first time: cargo-llvm-cov keeps its own target dir) and the
# json-summary the badge script reads.
coverage:
    node scripts/coverage-gate.mjs
    vp -C frontend test run --coverage --coverage.reporter=json-summary --coverage.reporter=text-summary

# Fuzzing (issue #88, docs/TESTING.md "Fuzzing"). libFuzzer via cargo-fuzz:
# needs the nightly toolchain and the cargo-fuzz subcommand
# (`rustup toolchain install nightly --profile minimal && cargo install
# cargo-fuzz --locked`). The run is time-boxed with -max_total_time and all
# artifacts stay inside the workspace: crash files land in
# sidecar/fuzz/artifacts/, the runtime corpus in sidecar/fuzz/corpus/
# (both gitignored; committed seeds are copied in per run).

# Fuzz one target for SECONDS seconds. First run compiles the instrumented
# build (minutes); later runs are incremental.
fuzz TARGET SECONDS="60":
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}/sidecar"
    export RUSTUP_TOOLCHAIN=nightly
    mkdir -p "fuzz/corpus/{{TARGET}}"
    cp fuzz/seeds/{{TARGET}}/* "fuzz/corpus/{{TARGET}}/"
    cargo fuzz run {{TARGET}} "fuzz/corpus/{{TARGET}}" -- \
        -max_total_time={{SECONDS}} -rss_limit_mb=4096 -timeout=25

# Short bounded pass over all four targets (the local proof run).
fuzz-smoke:
    just fuzz epub-parse 30
    just fuzz opf-xml 30
    just fuzz pdf-parse 30
    just fuzz json-rpc 30

# Nightly cadence (docs/TESTING.md): five minutes per target, run by
# .github/workflows/fuzz.yml. Never per-PR.
fuzz-ci:
    just fuzz epub-parse 300
    just fuzz opf-xml 300
    just fuzz pdf-parse 300
    just fuzz json-rpc 300
