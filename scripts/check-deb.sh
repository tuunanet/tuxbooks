#!/usr/bin/env bash
# Verify the Debian bundle produced by `just package` (electron-builder).
# This is the packaging regression gate: the deb must be installable-by-
# strangers, so its control metadata must match the package.json version
# (electron-builder writes a prerelease `-` as `~`), the desktop entry must
# be valid, the hicolor icons must be installed, and the bundled sidecar +
# PDFium resource must be present (docs/RELEASE.md).
# Unlike the Tauri-era payload, the Electron deb must NOT depend on
# libwebkit2gtk.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEB_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"

shopt -s nullglob
declared_version="$(jq -r .version "$CONF")"
# Debian sorts a prerelease before its final release; electron-builder
# writes the semver hyphen as a tilde (`0.1.12~pre.1`). The artifact name
# keeps the raw version.
deb_version="$(printf '%s' "$declared_version" | sed 's/-/~/g')"
debs=("$DEB_DIR"/exoshelf_"$declared_version"_*.deb)
shopt -u nullglob
if [ "${#debs[@]}" -ne 1 ]; then
  echo "check-deb: expected exactly one exoshelf_${declared_version}_*.deb in $DEB_DIR, found ${#debs[@]}" >&2
  echo "check-deb: run \`just package\` first" >&2
  exit 1
fi
deb="${debs[0]}"

fail() {
  echo "check-deb: FAIL: $*" >&2
  exit 1
}

echo "check-deb: inspecting $(basename "$deb")"

# --- control metadata -------------------------------------------------------
package="$(dpkg-deb -f "$deb" Package)"
version="$(dpkg-deb -f "$deb" Version)"
arch="$(dpkg-deb -f "$deb" Architecture)"
depends="$(dpkg-deb -f "$deb" Depends)"
description="$(dpkg-deb -f "$deb" Description)"

[ "$package" = "exoshelf" ] || fail "package name is $package, expected exoshelf"
[ "$version" = "$deb_version" ] ||
  fail "deb version $version does not match package.json $declared_version (expected $deb_version)"
case "$arch" in
amd64 | arm64) ;;
*) fail "unexpected architecture $arch" ;;
esac
case "$depends" in
*webkit*) fail "unexpected webkit runtime dependency (got: $depends)" ;;
esac
[ -n "$description" ] || fail "empty package description"

# --- payload ----------------------------------------------------------------
# The install dir follows electron-builder productName (ExoShelf, human-
# facing); the executable, desktop filename, icon name, and WM class stay
# the stable technical identifier exoshelf (executableName in
# electron-builder.yml).
payload="$(mktemp -d)"
trap 'rm -rf "$payload"' EXIT
dpkg-deb -x "$deb" "$payload"

[ -x "$payload/opt/ExoShelf/exoshelf" ] || fail "opt/ExoShelf/exoshelf missing or not executable"
[ -x "$payload/opt/ExoShelf/resources/sidecar/exoshelf" ] ||
  fail "bundled sidecar missing or not executable (resources/sidecar/exoshelf)"
[ -x "$payload/opt/ExoShelf/resources/sidecar/exoshelf-worker" ] ||
  fail "bundled document worker missing or not executable (resources/sidecar/exoshelf-worker)"
[ -f "$payload/opt/ExoShelf/resources/sidecar/libpdfium.so" ] ||
  fail "bundled PDFium resource missing (resources/sidecar/libpdfium.so)"
# The native window/taskbar icon at runtime (electron/main/index.ts
# appIconPath resolves resources/icons in packaged builds).
[ -f "$payload/opt/ExoShelf/resources/icons/512x512.png" ] ||
  fail "bundled window icon missing (resources/icons/512x512.png)"

# --- portability (glibc ABI floor) ------------------------------------------
# Shared with check-pacman.sh: the sidecar + worker are built in the pinned
# ubuntu:22.04 container, and a host build on a newer distro silently records
# the host's glibc as a hard requirement (docs/BUILD.md "Release sidecar ABI
# floor").
bash "$ROOT/scripts/check-glibc-floor.sh" \
  "$payload/opt/ExoShelf/resources/sidecar" "check-deb"

desktop="$payload/usr/share/applications/exoshelf.desktop"
[ -f "$desktop" ] || fail "desktop entry missing (usr/share/applications/exoshelf.desktop)"
grep -q '^Exec=' "$desktop" || fail "desktop entry has no Exec line"
grep -q '^Name=ExoShelf' "$desktop" ||
  fail "desktop entry Name is not ExoShelf (launcher identity)"
grep -q '^Icon=exoshelf' "$desktop" || fail "desktop entry has no Icon=exoshelf"
grep -q '^Type=Application' "$desktop" || fail "desktop entry is not Type=Application"
grep -q '^Terminal=false' "$desktop" || fail "desktop entry does not set Terminal=false"

icon_count="$(find "$payload/usr/share/icons/hicolor" -name 'exoshelf.png' 2>/dev/null | wc -l)"
[ "$icon_count" -ge 3 ] ||
  fail "expected at least 3 hicolor icon sizes, found $icon_count"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$desktop" || fail "desktop-file-validate rejected the desktop entry"
else
  echo "check-deb: desktop-file-validate not installed; skipped (structure still checked)"
fi

echo "check-deb: OK (version $version, $arch, $icon_count icons, sidecar + document worker + PDFium bundled, glibc floor OK)"
