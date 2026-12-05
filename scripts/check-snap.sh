#!/usr/bin/env bash
# Verify the classic-confinement snap produced by `just snap` (snapcraft).
# This is the packaging regression gate: the packed squashfs must carry the
# Electron payload with chrome-sandbox's setuid bit stored intact (classic
# keeps setuid alive and mksquashfs -all-root owns it root), the bundled
# sidecar + document worker + PDFium, the desktop entry and icon, classic
# confinement in meta/snap.yaml, and the package.json version (the version
# source of truth). All unprivileged: `unsquashfs -ll` shows the permissions
# AS STORED in the image even where extracting as non-root would strip the
# setuid bit.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAP_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"

shopt -s nullglob
declared_version="$(jq -r .version "$CONF")"
snaps=("$SNAP_DIR"/exoshelf_"$declared_version"_*.snap)
shopt -u nullglob
if [ "${#snaps[@]}" -ne 1 ]; then
  echo "check-snap: expected exactly one exoshelf_${declared_version}_*.snap in $SNAP_DIR, found ${#snaps[@]}" >&2
  echo "check-snap: run \`just snap\` first" >&2
  exit 1
fi
snap="${snaps[0]}"

fail() {
  echo "check-snap: FAIL: $*" >&2
  exit 1
}

echo "check-snap: inspecting $(basename "$snap")"

# Releases build x64 only, like the other artifacts.
case "$snap" in
*_amd64.snap) ;;
*) fail "unexpected architecture suffix (expected amd64)" ;;
esac

# --- payload (squashfs listing) ---------------------------------------------
listing="$(unsquashfs -ll "$snap")" || fail "unsquashfs -ll could not read the snap"

# awk (not grep | head) so a missing entry reports through fail() below
# instead of tripping `set -e -o pipefail` with no message.
chrome_line="$(awk '/ squashfs-root\/chrome-sandbox$/ {print; exit}' <<<"$listing")"
[ -n "$chrome_line" ] || fail "chrome-sandbox missing from the snap payload"
grep -q 'rwsr-xr-x' <<<"$chrome_line" ||
  fail "chrome-sandbox lost the setuid bit (stored mode: $(awk '{print $1}' <<<"$chrome_line"))"

# chrome-sandbox must stay the only privilege-carrying binary: anything else
# shipped setuid/setgid would silently widen what a classic snap may do.
# Column math: setuid lives in column 4 (owner-execute), setgid in column 7
# (group-execute) - the two alternatives anchor those slots.
setuid_lines="$(awk '/^[-bd]..[sS]|^[-bd].....[sS]/ {print}' <<<"$listing" |
  grep -v ' squashfs-root/chrome-sandbox$' || true)"
[ -z "$setuid_lines" ] || fail "unexpected setuid/setgid payload entries (chrome-sandbox must be the only one): $setuid_lines"

for entry in \
  exoshelf \
  resources/sidecar/exoshelf \
  resources/sidecar/exoshelf-worker \
  resources/sidecar/libpdfium.so \
  resources/icons/512x512.png \
  meta/gui/exoshelf.desktop \
  meta/gui/icon.png; do
  grep -q " squashfs-root/$entry\$" <<<"$listing" || fail "expected payload entry missing: $entry"
done

# --- metadata + desktop entry + portability ---------------------------------
extract="$(mktemp -d)"
trap 'rm -rf "$extract"' EXIT
unsquashfs -no-progress -d "$extract" "$snap" \
  meta/snap.yaml meta/gui/exoshelf.desktop resources/sidecar >/dev/null ||
  fail "unsquashfs could not extract the snap metadata"

snap_name="$(sed -n 's/^name: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$snap_name" = "exoshelf" ] || fail "meta/snap.yaml name is '$snap_name', expected exoshelf"
confinement="$(sed -n 's/^confinement: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$confinement" = "classic" ] || fail "meta/snap.yaml confinement is '$confinement', expected classic"
grade="$(sed -n 's/^grade: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$grade" = "stable" ] || fail "meta/snap.yaml grade is '$grade', expected stable"
snap_version="$(sed -n 's/^version: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$snap_version" = "$declared_version" ] ||
  fail "meta/snap.yaml version $snap_version does not match package.json $declared_version"

desktop="$extract/meta/gui/exoshelf.desktop"
[ -f "$desktop" ] || fail "desktop entry missing (meta/gui/exoshelf.desktop)"
grep -q '^Exec=exoshelf' "$desktop" || fail "desktop entry has no Exec=exoshelf line"
grep -q '^Name=ExoShelf' "$desktop" ||
  fail "desktop entry Name is not ExoShelf (launcher identity)"
grep -q '^Icon=\${SNAP}/meta/gui/icon.png' "$desktop" ||
  fail "desktop entry does not point at the snap's meta/gui icon"
grep -q '^Type=Application' "$desktop" || fail "desktop entry is not Type=Application"
grep -q '^Terminal=false' "$desktop" || fail "desktop entry does not set Terminal=false"
grep -q '^Categories=Office;Viewer;Literature;' "$desktop" ||
  fail "desktop entry Categories do not mirror the deb"

# Portability check shared with check-deb.sh: the sidecar + worker must stay
# within the pinned glibc floor (docs/BUILD.md "Release sidecar ABI floor").
bash "$ROOT/scripts/check-glibc-floor.sh" \
  "$extract/resources/sidecar" "check-snap"

if command -v desktop-file-validate >/dev/null 2>&1; then
  # snapd expands ${SNAP} to the /snap/<name>/current mount dir when it
  # publishes the desktop file; the raw form reads as a relative path to the
  # validator, so validate the expanded form snapd actually generates.
  sed 's|\${SNAP}|/snap/exoshelf/current|g' "$desktop" \
    >"$extract/exoshelf-expanded.desktop"
  desktop-file-validate "$extract/exoshelf-expanded.desktop" ||
    fail "desktop-file-validate rejected the desktop entry"
else
  echo "check-snap: desktop-file-validate not installed; skipped (structure still checked)"
fi

echo "check-snap: OK (version $snap_version, amd64, classic/stable, chrome-sandbox setuid, sidecar + document worker + PDFium bundled, glibc floor OK)"
