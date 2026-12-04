#!/usr/bin/env bash
# Build the Flatpak single-file bundle (`just package Flatpak`).
#
# The manifest rebuilds the app from source inside the flatpak sandbox
# (packaging/flatpak/io.github.tuunanet.exoshelf.yml; ADR 0021), so this
# never runs electron-builder and consumes no `just build` artifacts. It:
#   1. regenerates the manifest's two generated source JSONs at the commit
#      the manifest pins — never from the current checkout's lockfiles,
#      which drift between releases (packaging/flatpak/README.md);
#   2. runs flatpak-builder into a local repo;
#   3. exports dist-packages/exoshelf-<version>-x86_64.flatpak via
#      `flatpak build-bundle` (what the release attaches and
#      scripts/check-flatpak.sh installs).
#
# Scratch dirs default under dist-packages/ (gitignored) and are
# overridable so a developer can point them at a warm cache:
#   EXOSHELF_FLATPAK_BUILD_DIR / EXOSHELF_FLATPAK_REPO_DIR /
#   EXOSHELF_FLATPAK_STATE_DIR
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT/packaging/flatpak/io.github.tuunanet.exoshelf.yml"
APP_ID=io.github.tuunanet.exoshelf

build_dir="${EXOSHELF_FLATPAK_BUILD_DIR:-$ROOT/dist-packages/.flatpak-build}"
repo_dir="${EXOSHELF_FLATPAK_REPO_DIR:-$ROOT/dist-packages/.flatpak-repo}"
state_dir="${EXOSHELF_FLATPAK_STATE_DIR:-$ROOT/dist-packages/.flatpak-state}"

fail() {
  echo "package-flatpak: FAIL: $*" >&2
  exit 1
}

for tool in flatpak-builder jq git; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed (docs/BUILD.md 'Flatpak packaging')"
done

declared_version="$(jq -r .version "$ROOT/package.json")"

# The manifest pins one release tag (its `type: git` source). The bundle
# is named for package.json but built from the pinned tag's tree, so the
# two are asserted together: a version bump that forgot the manifest
# re-pin would otherwise ship old code under the new version's name.
pinned_tag="$(grep -m1 -E '^[[:space:]]+tag: v' "$MANIFEST" | awk '{print $2}')" ||
  fail "manifest has no pinned tag"
[ "$pinned_tag" = "v$declared_version" ] ||
  fail "manifest pins $pinned_tag but package.json declares $declared_version; re-pin the manifest and regenerate the sources at the release commit (packaging/flatpak/README.md)"
pinned_commit="$(grep -m1 -E '^[[:space:]]+commit: [0-9a-f]{40}$' "$MANIFEST" | awk '{print $2}')" || true
if [ -n "$pinned_commit" ]; then
  # `commit:` is optional (packaging/flatpak/README.md): flatpak-builder
  # resolves the pinned tag and rejects a commit that differs from it, and
  # the tagged commit cannot contain its own SHA, so release manifests pin
  # the tag alone. A present commit must match the tag, which is the
  # assertion the builder makes below.
  tag_commit="$(git -C "$ROOT" rev-parse -q --verify "refs/tags/$pinned_tag^{commit}" 2>/dev/null || true)"
  if [ -z "$tag_commit" ]; then
    git -C "$ROOT" fetch --depth 1 origin "refs/tags/$pinned_tag:refs/tags/$pinned_tag" >/dev/null 2>&1 || true
    tag_commit="$(git -C "$ROOT" rev-parse -q --verify "refs/tags/$pinned_tag^{commit}" 2>/dev/null || true)"
  fi
  [ -n "$tag_commit" ] ||
    fail "manifest carries a commit but $pinned_tag does not exist yet; pin the tag alone"
  [ "$pinned_commit" = "$tag_commit" ] ||
    fail "manifest pins commit $pinned_commit but $pinned_tag resolves to $tag_commit; flatpak-builder rejects the pair"
else
  # Tag-only pin: the tag's commit once it exists (a release build), HEAD
  # before it is cut.
  pinned_commit="$(git -C "$ROOT" rev-parse -q --verify "refs/tags/$pinned_tag^{commit}" 2>/dev/null || git -C "$ROOT" rev-parse HEAD)"
fi

# Read the lockfiles at the pinned commit. On a release build that commit
# is HEAD (the tag resolves to it); otherwise check it out into a
# throwaway worktree so the current checkout stays untouched. A shallow
# clone may not carry the pinned commit: fetch the single tag then.
head_commit="$(git -C "$ROOT" rev-parse HEAD)"
source_root="$ROOT"
worktree=""
pin_checkout() {
  if git -C "$ROOT" worktree add --detach "$worktree" "$pinned_commit" >/dev/null 2>&1; then
    return 0
  fi
  git -C "$ROOT" fetch --depth 1 origin "refs/tags/$pinned_tag:refs/tags/$pinned_tag" >/dev/null 2>&1 ||
    fail "cannot obtain the pinned commit $pinned_commit (fetch of $pinned_tag failed)"
  git -C "$ROOT" worktree add --detach "$worktree" "$pinned_commit" >/dev/null 2>&1 ||
    fail "cannot check out the pinned commit $pinned_commit"
}
if [ "$head_commit" != "$pinned_commit" ]; then
  worktree="$(mktemp -d)"
  pin_checkout
  source_root="$worktree"
fi
cleanup() {
  if [ -n "$worktree" ]; then
    git -C "$ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || rm -rf "$worktree"
  fi
}
trap cleanup EXIT

echo "package-flatpak: regenerating source JSONs at $pinned_tag ($pinned_commit)"
bash "$ROOT/scripts/gen-flatpak-sources.sh" "$source_root"

echo "package-flatpak: building with flatpak-builder (state: $state_dir)"
mkdir -p "$build_dir" "$repo_dir" "$state_dir"
flatpak-builder --user --force-clean \
  --repo="$repo_dir" --state-dir="$state_dir" \
  "$build_dir" "$MANIFEST"

bundle="$ROOT/dist-packages/exoshelf-$declared_version-x86_64.flatpak"
mkdir -p "$ROOT/dist-packages"
rm -f "$bundle"
echo "package-flatpak: exporting $(basename "$bundle")"
flatpak build-bundle "$repo_dir" "$bundle" "$APP_ID"

echo "package-flatpak: OK ($(du -h "$bundle" | cut -f1))"
