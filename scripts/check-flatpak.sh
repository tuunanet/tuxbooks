#!/usr/bin/env bash
# Verify the Flatpak bundle built by `just package Flatpak`
# (scripts/package-flatpak.sh).
#
# The gate installs the bundle into a throwaway flatpak user installation
# (a temp XDG_DATA_HOME, so the host's flatpak state is never touched;
# runtime refs resolve through the flathub remote exactly as on a user's
# first install, sideloading any objects already cached on the host), then
# boot-probes the installed app under Xvfb on a scratch library. A bundle
# that installs but does not boot fails the build like any other test.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"
MANIFEST="$ROOT/packaging/flatpak/io.github.tuunanet.exoshelf.yml"
APP_ID=io.github.tuunanet.exoshelf

shopt -s nullglob
declared_version="$(jq -r .version "$CONF")"
bundles=("$IMAGE_DIR"/exoshelf-"$declared_version"-x86_64.flatpak)
shopt -u nullglob
if [ "${#bundles[@]}" -ne 1 ]; then
  echo "check-flatpak: expected exactly one exoshelf-${declared_version}-x86_64.flatpak in $IMAGE_DIR, found ${#bundles[@]}" >&2
  echo "check-flatpak: run \`just package Flatpak\` first" >&2
  exit 1
fi
bundle="${bundles[0]}"

fail() {
  echo "check-flatpak: FAIL: $*" >&2
  exit 1
}

for tool in flatpak jq xvfb-run; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed (xvfb-run: the xvfb package; docs/BUILD.md 'Flatpak packaging')"
done

# The bundle's filename comes from package.json but its payload is the
# pinned tag's source tree: the manifest must pin the packaged version.
pinned_tag="$(grep -m1 -E '^[[:space:]]+tag: v' "$MANIFEST" | awk '{print $2}')" ||
  fail "manifest has no pinned tag"
[ "$pinned_tag" = "v$declared_version" ] ||
  fail "manifest pins $pinned_tag but package.json declares $declared_version"

# --- throwaway user installation ---------------------------------------------
# XDG_DATA_HOME relocates flatpak's --user installation into the temp work
# dir; the sideload-repos symlink publishes the host user repo as a local
# object source so cached runtimes are not re-downloaded (anything missing
# still comes from the flathub remote, as on a user's first install).
work="$(mktemp -d)"
mkdir -p "$HOME/.cache"
probe_home="$(mktemp -d "$HOME/.cache/exoshelf-flatpak-gate.XXXXXX")"
cleanup() {
  flatpak --user uninstall -y --noninteractive "$APP_ID" >/dev/null 2>&1 || true
  rm -rf "$work" "$probe_home"
}
trap cleanup EXIT
export XDG_DATA_HOME="$work/xdg-data"
mkdir -p "$XDG_DATA_HOME/flatpak/sideload-repos"
host_user_repo="$HOME/.local/share/flatpak/repo"
if [ -d "$host_user_repo" ]; then
  ln -s "$host_user_repo" "$XDG_DATA_HOME/flatpak/sideload-repos/host-user-repo"
fi
flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo ||
  fail "cannot add the flathub remote (network down?)"

echo "check-flatpak: installing $(basename "$bundle") into a throwaway installation"
flatpak --user install -y --noninteractive "$bundle" ||
  fail "flatpak install failed (unresolvable runtime refs? log above)"

# --- boot probe ----------------------------------------------------------------
# The tuxbooks-0f36.5-proven pattern (scripts/check-appimage.sh):
# EXOSHELF_BOOT_PROBE=1 with scratch TEST_DATABASE_PATH / TEST_LIBRARY_PATH
# and a bounded timeout; a healthy run prints "[boot] renderer mounted" and
# the exoshelf:// probe results, then idles until the timeout kills it.
# Xvfb is forced (not only when DISPLAY is unset, like `just snap-install`):
# a desktop session's compositor socket must not leak into the probe.
# Scratch paths live under $HOME because the sandbox's only filesystem
# grants are home and /run/media (ADR 0021 D4) — a /tmp path is invisible
# to the app under probe.
#
# The session bus wraps only the probe. Running install and probe under one
# continuous bus hung the app on GitHub runners (silent 180s, then
# "error: app ... not installed") while the same bundle booted fine when
# the probe ran under a fresh bus (v0.2.4, bd tuxbooks-k7ld), so
# dbus-run-session starts here, after the install.
boot_log="$work/boot.log"
mkdir -p "$probe_home/library"
echo "check-flatpak: boot-probing the installed app (180s bound)"
set +e
TEST_DATABASE_PATH="$probe_home/catalog.db" \
TEST_LIBRARY_PATH="$probe_home/library" \
ELECTRON_OZONE_PLATFORM_HINT=x11 \
EXOSHELF_BOOT_PROBE=1 \
timeout --kill-after=15 180 env -u WAYLAND_DISPLAY \
  xvfb-run --auto-servernum \
  dbus-run-session flatpak --user run "$APP_ID" >"$boot_log" 2>&1
set -e
cat "$boot_log"
grep -q '\[boot\] renderer mounted' "$boot_log" ||
  fail "the installed app did not mount the app shell (probe log above)"
grep -q '\[boot\] exoshelf://book/1 ->' "$boot_log" ||
  fail "the installed app did not answer the exoshelf:// probe (probe log above)"

echo "check-flatpak: OK (version $declared_version, manifest pin $pinned_tag, install + boot probe passed)"
