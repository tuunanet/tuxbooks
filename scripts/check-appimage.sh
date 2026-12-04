#!/usr/bin/env bash
# Verify the AppImage produced by `just package` (electron-builder).
#
# The AppImage's entry point is the runtime binary prepended to the squashfs,
# not our code, so this gate pins it to AppImage's static type2-runtime and
# then checks the payload it exposes (rationale: docs/RELEASE.md "AppImage
# specifics").
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE_DIR="$ROOT/dist-packages"
CONF="$ROOT/package.json"

shopt -s nullglob
declared_version="$(jq -r .version "$CONF")"
images=("$IMAGE_DIR"/exoshelf-"$declared_version"-x86_64.AppImage)
shopt -u nullglob
if [ "${#images[@]}" -ne 1 ]; then
  echo "check-appimage: expected exactly one exoshelf-${declared_version}-x86_64.AppImage in $IMAGE_DIR, found ${#images[@]}" >&2
  echo "check-appimage: run \`just package\` first" >&2
  exit 1
fi
image="${images[0]}"

fail() {
  echo "check-appimage: FAIL: $*" >&2
  exit 1
}

work="$(mktemp -d)"
probe_home="$(mktemp -d)"
trap 'rm -rf "$work" "$probe_home"' EXIT

echo "check-appimage: inspecting $(basename "$image")"

# --- runtime (the part that has to work before our code runs) ---------------
# The version line goes to stderr; the legacy runtime prints "Version: <hash>"
# there, which is exactly what the case below rejects.
runtime_version="$("$image" --appimage-version 2>&1)" ||
  fail "--appimage-version failed (runtime cannot start)"
case "$runtime_version" in
*type2-runtime*) ;;
*)
  fail "runtime is not AppImage's static type2-runtime (got: $runtime_version); check toolsets.appimage in electron-builder.yml"
  ;;
esac

# The static runtime links FUSE in; the legacy one dlopen()s libfuse.so.2 at
# exec time. The runtime header is ~1 MB and the squashfs follows it, so scan
# a 2 MB window: enough headroom for a runtime bump, no walk over the payload.
head -c 2000000 "$image" >"$work/runtime-header"
if grep -aq 'libfuse\.so\.2' "$work/runtime-header"; then
  fail "runtime references libfuse.so.2; users on Ubuntu 22.04+ cannot start it"
fi

file "$image" | grep -q 'static-pie linked' ||
  fail "runtime is not statically linked: $(file -b "$image")"

# --- update information ------------------------------------------------------
# Embedded update info is what AppImageUpdate consumes for delta downloads
# and what the appimage.github.io listing reads (docs/RELEASE.md "AppImage
# specifics"). The runtime prints the embedded string, "false" (or fails)
# when there is none; the .zsync release asset must match it.
update_info="$("$image" --appimage-updateinformation 2>/dev/null)" || update_info=""
if [ -z "$update_info" ] || [ "$update_info" = "false" ]; then
  fail "no update information embedded in the AppImage (AppImageUpdate cannot delta-update it; docs/RELEASE.md \"AppImage specifics\")"
fi
printf '%s\n' "$update_info" |
  grep -q '^gh-releases-zsync|tuunanet|exoshelf|latest|exoshelf-.*-x86_64\.AppImage\.zsync$' ||
  fail "unexpected embedded update information: $update_info"
[ -f "$IMAGE_DIR/exoshelf-$declared_version-x86_64.AppImage.zsync" ] ||
  fail "missing .AppImage.zsync delta metadata next to the image (scripts/embed-appimage-update-info.sh)"
echo "check-appimage: embedded update information OK ($update_info)"

# --- payload ----------------------------------------------------------------
# `--appimage-extract` runs without mounting, so the gate works in containers
# and on hosts without FUSE.
mkdir "$work/payload"
(cd "$work/payload" && "$image" --appimage-extract >/dev/null) ||
  fail "--appimage-extract failed"
appdir="$work/payload/squashfs-root"

[ -x "$appdir/AppRun" ] || fail "AppRun missing or not executable"
[ -x "$appdir/exoshelf" ] || fail "exoshelf binary missing or not executable"
[ -x "$appdir/resources/sidecar/exoshelf" ] ||
  fail "bundled sidecar missing or not executable (resources/sidecar/exoshelf)"
[ -x "$appdir/resources/sidecar/exoshelf-worker" ] ||
  fail "bundled document worker missing or not executable (resources/sidecar/exoshelf-worker)"
[ -f "$appdir/resources/sidecar/libpdfium.so" ] ||
  fail "bundled PDFium resource missing (resources/sidecar/libpdfium.so)"
[ -f "$appdir/resources/icons/512x512.png" ] ||
  fail "bundled window icon missing (resources/icons/512x512.png)"

desktop="$appdir/exoshelf.desktop"
[ -f "$desktop" ] || fail "desktop entry missing (exoshelf.desktop)"
grep -q '^Exec=AppRun ' "$desktop" || fail "desktop entry does not launch through AppRun"
grep -q '^Name=ExoShelf' "$desktop" || fail "desktop entry Name is not ExoShelf"
grep -q '^Icon=exoshelf' "$desktop" || fail "desktop entry has no Icon=exoshelf"
grep -q '^Type=Application' "$desktop" || fail "desktop entry is not Type=Application"
grep -q '^Terminal=false' "$desktop" || fail "desktop entry does not set Terminal=false"
grep -q "^X-AppImage-Version=$declared_version\$" "$desktop" ||
  fail "desktop entry version does not match package.json $declared_version"
if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$desktop" || fail "desktop-file-validate rejected the desktop entry"
fi
# The appimage.github.io catalog lint requires exactly one desktop file at
# the AppDir root.
desktop_count="$(find "$appdir" -maxdepth 1 -name '*.desktop' | wc -l)"
[ "$desktop_count" -eq 1 ] || fail "expected exactly one root desktop file, found $desktop_count"

# --- AppStream metainfo ------------------------------------------------------
# The appimage.github.io catalog and app stores read summary, license,
# screenshots, and the release list from usr/share/metainfo/
# (docs/RELEASE.md "AppImage specifics"). The newest <release> must carry
# the packaged version: scripts/bump-version.sh inserts it, so a missing
# entry means the release checklist was done by hand.
metainfo="$appdir/usr/share/metainfo/com.exoshelf.app.appdata.xml"
[ -f "$metainfo" ] || fail "AppStream metainfo missing (usr/share/metainfo/com.exoshelf.app.appdata.xml)"
grep -A1 '<releases>' "$metainfo" | grep -q "<release version=\"$declared_version\"" ||
  fail "metainfo's newest <release> is not the packaged version $declared_version (bump-version.sh inserts it at the top; fix by hand otherwise)"
# The metainfo's reverse-DNS id pairs with a desktop file of the same name
# under usr/share/applications/ (appstreamcli's lookup, and the reason the
# static copy exists). That copy is generated-desktop-file content: fail the
# build when it drifts from the generated exoshelf.desktop (order-insensitive
# diff; the root file alone carries X-AppImage-Version, which electron-builder
# stamps at package time).
appdesktop="$appdir/usr/share/applications/com.exoshelf.app.desktop"
[ -f "$appdesktop" ] || fail "desktop-file copy missing (usr/share/applications/com.exoshelf.app.desktop)"
if ! diff <(grep -v '^X-AppImage-Version=' "$desktop" | sort) \
          <(grep -v '^X-AppImage-Version=' "$appdesktop" | sort) >/dev/null; then
  fail "usr/share/applications/com.exoshelf.app.desktop drifted from the generated exoshelf.desktop; update build/appstream/com.exoshelf.app.desktop"
fi
if command -v appstreamcli >/dev/null 2>&1; then
  # validate-tree exits non-zero for warnings and infos too (1=errors,
  # 2=warnings, 3=infos). The metainfo itself stays warning-free for the
  # catalog (its lint fatals on any non-zero exit), but this gate fatals on
  # errors only: the validator here and the catalog runner's can differ, and
  # a warning one emits the other may not. Warnings and infos print.
  appstream_out="$(appstreamcli validate-tree "$appdir" 2>&1)" &&
    appstream_rc=0 || appstream_rc=$?
  if [ "$appstream_rc" -eq 1 ] || printf '%s' "$appstream_out" | grep -q '^E: '; then
    fail "appstreamcli validate-tree rejected the AppDir: $appstream_out"
  fi
  [ -z "$appstream_out" ] || printf '%s\n' "$appstream_out"
else
  echo "check-appimage: skipped appstreamcli validation (not installed)"
fi

# --- self-mount (best effort) ----------------------------------------------
# Mounting needs /dev/fuse and a setuid fusermount helper; the runtime skips a
# helper without the bit, so one cannot mount here. Skip when the host cannot
# mount at all (containers, CI runners), fail when it can and the image
# cannot.
mount_helper=""
if [ -e /dev/fuse ]; then
  for candidate in fusermount3 fusermount; do
    helper_path="$(command -v "$candidate" || true)"
    if [ -n "$helper_path" ] && [ -u "$helper_path" ]; then
      mount_helper="$helper_path"
      break
    fi
  done
fi
if [ -z "$mount_helper" ]; then
  echo "check-appimage: skipped self-mount probe (no /dev/fuse or setuid fusermount helper)"
else
  # APPIMAGE_EXTRACT_AND_RUN makes the runtime bypass mounting and reject
  # --appimage-mount, so clear it for the probe.
  set +e
  mount_out="$(env -u APPIMAGE_EXTRACT_AND_RUN timeout 10 "$image" --appimage-mount 2>&1)"
  mount_rc=$?
  set -e
  # Success prints the mount point and waits for EOF; exit 124 means the
  # image stayed mounted until the timeout.
  if [ "$mount_rc" -ne 124 ] || ! printf '%s\n' "$mount_out" | grep -q '^/'; then
    fail "self-mount failed (exit $mount_rc): $mount_out"
  fi
  echo "check-appimage: self-mount OK ($mount_out)"
fi

# --- boot probe --------------------------------------------------------------
# Start the image through its runtime on a scratch profile — the packaged
# counterpart of justfile snap-install's probe, and what the
# appimage.github.io catalog's bot does before it screenshots a listing: an
# image whose payload cannot boot cannot be listed.
# APPIMAGE_EXTRACT_AND_RUN bypasses mounting, so the probe runs where this
# gate runs (containers and CI runners without /dev/fuse). Electron's
# sandbox needs the SUID helper (a setuid bit does not survive a mounted
# squashfs) or unprivileged user namespaces; hosts that restrict userns
# (Ubuntu 23.10+) abort before our code runs. The probe boots plain first
# and retries once with --no-sandbox when the shell never mounts, so the
# payload is proven under both kernel policies and the log records which
# one applied.
if [ -z "${DISPLAY:-}" ]; then
  command -v xvfb-run >/dev/null 2>&1 ||
    fail "no DISPLAY and no xvfb-run: install the xvfb package to boot-probe the image"
  display_prefix=(xvfb-run --auto-servernum)
else
  display_prefix=()
fi
probe_profile="$probe_home/config"
mkdir -p "$probe_profile" "$probe_home/library"
boot_log="$work/boot.log"
boot_probe() {
  set +e
  timeout --kill-after=15 180 env -u WAYLAND_DISPLAY \
    ELECTRON_OZONE_PLATFORM_HINT=x11 \
    APPIMAGE_EXTRACT_AND_RUN=1 \
    EXOSHELF_BOOT_PROBE=1 \
    TEST_DATABASE_PATH="$probe_home/catalog.db" \
    TEST_LIBRARY_PATH="$probe_home/library" \
    XDG_CONFIG_HOME="$probe_profile" \
    "${display_prefix[@]}" "$image" "$@" >"$boot_log" 2>&1
  set -e
}
echo "check-appimage: boot-probing the image (180s bound per attempt; the app idles once mounted)"
boot_probe
if ! grep -q '\[boot\] renderer mounted' "$boot_log"; then
  echo "check-appimage: plain boot did not reach the app shell; retrying with --no-sandbox (userns-restricted host)"
  boot_probe --no-sandbox
fi
cat "$boot_log"
grep -q '\[boot\] renderer mounted' "$boot_log" ||
  fail "the image did not mount the app shell (probe log above)"
grep -q '\[boot\] exoshelf://book/1 ->' "$boot_log" ||
  fail "the image did not answer the exoshelf:// probe (probe log above)"

echo "check-appimage: OK (version $declared_version, static type2-runtime, payload complete, boot probe passed)"
