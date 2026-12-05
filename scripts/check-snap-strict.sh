#!/usr/bin/env bash
# Verify the strict-confinement experiment snap produced by `just
# snap-strict` (bd tuxbooks-6g1.7). The mirror image of check-snap.sh: where
# classic asserts chrome-sandbox's setuid bit, this asserts the opposite
# world - strict bans setuid, so the payload must carry NO privilege-carrying
# file and NO chrome-sandbox at all (a present-but-misconfigured helper makes
# Chromium refuse to start outright instead of falling back to unprivileged
# user namespaces, which is the experiment's only sandbox path). Also
# verifies the exoshelf-strict identity, strict/stable metadata, the Electron
# payload (sidecar + document worker + PDFium), the desktop entry and icon,
# and the package.json version (the version source of truth). All
# unprivileged: `unsquashfs -ll` shows the permissions AS STORED in the image
# even where extracting as non-root would strip the setuid bit.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SNAP_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"

shopt -s nullglob
declared_version="$(jq -r .version "$CONF")"
snaps=("$SNAP_DIR"/exoshelf-strict_"$declared_version"_*.snap)
shopt -u nullglob
if [ "${#snaps[@]}" -ne 1 ]; then
  echo "check-snap-strict: expected exactly one exoshelf-strict_${declared_version}_*.snap in $SNAP_DIR, found ${#snaps[@]}" >&2
  echo "check-snap-strict: run \`just snap-strict\` first" >&2
  exit 1
fi
snap="${snaps[0]}"

fail() {
  echo "check-snap-strict: FAIL: $*" >&2
  exit 1
}

echo "check-snap-strict: inspecting $(basename "$snap")"

# Releases build x64 only, like the other artifacts.
case "$snap" in
*_amd64.snap) ;;
*) fail "unexpected architecture suffix (expected amd64)" ;;
esac

# --- payload (squashfs listing) ---------------------------------------------
listing="$(unsquashfs -ll "$snap")" || fail "unsquashfs -ll could not read the snap"

# Strict bans setuid outright: nothing in the payload may carry the bit.
# The payload listing is the ground truth even where a host extraction would
# strip modes. Column math: setuid lives in column 4 (owner-execute), setgid
# in column 7 (group-execute) - the two alternatives anchor those slots.
setuid_lines="$(awk '/^[-bd]..[sS]|^[-bd].....[sS]/ {print}' <<<"$listing" || true)"
[ -z "$setuid_lines" ] ||
  fail "unexpected setuid/setgid payload entries (strict bans them): $setuid_lines"

if grep -q ' squashfs-root/chrome-sandbox$' <<<"$listing"; then
  fail "chrome-sandbox shipped in the strict snap (must be deleted: a present-but-misconfigured helper makes Chromium refuse to start)"
fi

for entry in \
  exoshelf \
  exoshelf-strict-launcher \
  resources/sidecar/exoshelf \
  resources/sidecar/exoshelf-worker \
  resources/sidecar/libpdfium.so \
  resources/icons/512x512.png \
  meta/gui/exoshelf-strict.desktop \
  meta/gui/icon.png; do
  grep -q " squashfs-root/$entry\$" <<<"$listing" || fail "expected payload entry missing: $entry"
done

# --- metadata + desktop entry + portability ---------------------------------
extract="$(mktemp -d)"
trap 'rm -rf "$extract"' EXIT
unsquashfs -no-progress -d "$extract" "$snap" \
  meta/snap.yaml meta/gui/exoshelf-strict.desktop exoshelf-strict-launcher resources/sidecar >/dev/null ||
  fail "unsquashfs could not extract the snap metadata"

snap_name="$(sed -n 's/^name: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$snap_name" = "exoshelf-strict" ] ||
  fail "meta/snap.yaml name is '$snap_name', expected exoshelf-strict"
confinement="$(sed -n 's/^confinement: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$confinement" = "strict" ] ||
  fail "meta/snap.yaml confinement is '$confinement', expected strict"
grade="$(sed -n 's/^grade: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$grade" = "stable" ] || fail "meta/snap.yaml grade is '$grade', expected stable"
snap_version="$(sed -n 's/^version: *//p' "$extract/meta/snap.yaml" | head -n1)"
[ "$snap_version" = "$declared_version" ] ||
  fail "meta/snap.yaml version $snap_version does not match package.json $declared_version"

desktop="$extract/meta/gui/exoshelf-strict.desktop"
[ -f "$desktop" ] || fail "desktop entry missing (meta/gui/exoshelf-strict.desktop)"
grep -q '^Exec=exoshelf' "$desktop" || fail "desktop entry has no Exec=exoshelf line"
grep -q '^Name=ExoShelf' "$desktop" ||
  fail "desktop entry Name is not ExoShelf (launcher identity)"
grep -q '^Icon=\${SNAP}/meta/gui/icon.png' "$desktop" ||
  fail "desktop entry does not point at the snap's meta/gui icon"
grep -q '^Type=Application' "$desktop" || fail "desktop entry is not Type=Application"
grep -q '^Terminal=false' "$desktop" || fail "desktop entry does not set Terminal=false"
grep -q '^Categories=Office;Viewer;Literature;' "$desktop" ||
  fail "desktop entry Categories do not mirror the deb"

# ADR 0022's flag is the decision the whole variant rests on, so the gate
# locks it into the launcher: silent removal would put the snap back on the
# namespace-denied abort path the probe measured.
grep -q -- '--no-sandbox' "$extract/exoshelf-strict-launcher" ||
  fail "the launcher lost --no-sandbox (ADR 0022)"

# Portability check shared with check-deb.sh: the sidecar + worker must stay
# within the pinned glibc floor (docs/BUILD.md "Release sidecar ABI floor").
# Under strict the payload runs against core24's glibc, so staying above the
# floor matters as much as it does for the deb.
bash "$ROOT/scripts/check-glibc-floor.sh" \
  "$extract/resources/sidecar" "check-snap-strict"

if command -v desktop-file-validate >/dev/null 2>&1; then
  # snapd expands ${SNAP} to the /snap/<name>/current mount dir when it
  # publishes the desktop file; the raw form reads as a relative path to the
  # validator, so validate the expanded form snapd actually generates.
  sed 's|\${SNAP}|/snap/exoshelf-strict/current|g' "$desktop" \
    >"$extract/exoshelf-strict-expanded.desktop"
  desktop-file-validate "$extract/exoshelf-strict-expanded.desktop" ||
    fail "desktop-file-validate rejected the desktop entry"
else
  echo "check-snap-strict: desktop-file-validate not installed; skipped (structure still checked)"
fi

echo "check-snap-strict: OK (version $snap_version, amd64, strict/stable, no setuid payload, no chrome-sandbox, sidecar + document worker + PDFium bundled, glibc floor OK)"
