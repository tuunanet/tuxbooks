#!/usr/bin/env bash
# Embed AppImageUpdate update information into the built AppImage and write
# its .zsync delta-metadata file (docs/RELEASE.md "AppImage specifics").
#
# electron-builder 26 dropped the old updateInformation option (it targets
# electron-updater's channel YAML instead), but the AppImage-native format
# is self-assemblable: a type 2 AppImage is the runtime ELF followed by the
# squashfs payload, and the runtime reserves a fixed-size `.upd_info`
# section for the update string. appimagetool -u embeds the string with
# objcopy; this script does the same against the image electron-builder
# already produced, so the runtime and the payload stay byte for byte what
# electron-builder built — only the 1 KiB section changes. zsyncmake then
# writes the .zsync asset the release workflow uploads.
#
# Requires objcopy (binutils) and zsyncmake (zsync; Debian/Ubuntu package
# name zsync). Runs as part of `just package` whenever the AppImage target
# is selected.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"
declared_version="$(jq -r .version "$CONF")"

image="$IMAGE_DIR/exoshelf-$declared_version-x86_64.AppImage"
zsync="$image.zsync"
[ -f "$image" ] || {
  echo "embed-update-info: missing $image; run electron-builder first" >&2
  exit 1
}
for tool in objcopy jq zsyncmake; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "embed-update-info: $tool is missing (binutils / zsync packages; docs/BUILD.md)" >&2
    exit 1
  }
done

update_info="gh-releases-zsync|tuunanet|exoshelf|latest|exoshelf-$declared_version-x86_64.AppImage.zsync"

# Idempotent: an already-patched image with a fresh .zsync needs nothing.
current="$("$image" --appimage-updateinformation 2>/dev/null)" || current=""
if [ "$current" = "$update_info" ] && [ -f "$zsync" ] && [ "$zsync" -nt "$image" ]; then
  echo "embed-update-info: already embedded and up to date"
  exit 0
fi

offset="$("$image" --appimage-offset)"
runtime_copy="$IMAGE_DIR/.runtime-copy"
payload="$IMAGE_DIR/.payload.squashfs"
info_file="$IMAGE_DIR/.upd_info"
trap 'rm -f "$runtime_copy" "$payload" "$info_file"' EXIT

# The section is 1 KiB of reserved space in the runtime, so the replacement
# must fit and objcopy keeps the section size — and with it the payload
# offset — unchanged.
head -c "$offset" "$image" >"$runtime_copy"
tail -c +$((offset + 1)) "$image" >"$payload"
printf '%s\0' "$update_info" >"$info_file"
objcopy --update-section ".upd_info=$info_file" "$runtime_copy"
cat "$runtime_copy" "$payload" >"$image"
chmod +x "$image"

echo "embed-update-info: writing $zsync"
zsyncmake "$image" -o "$zsync" \
  -u "https://github.com/tuunanet/exoshelf/releases/download/v$declared_version/$(basename "$image")" \
  >/dev/null

echo "embed-update-info: OK ($update_info)"
