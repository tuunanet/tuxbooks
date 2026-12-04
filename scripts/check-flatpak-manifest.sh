#!/usr/bin/env bash
# The PR-job slice of the Flatpak gate (tuxbooks-0f36.8). The heavy
# flatpak-builder source build is release-only (.github/workflows/release.yml)
# — it would roughly double CI's packaging job on every packaging-relevant
# change — so pull requests validate the recipe instead:
#   1. the manifest parses with the real builder (--show-manifest);
#   2. the manifest pins package.json's version (no drift);
#   3. regenerating the two generated source JSONs at the pinned tag's
#      commit (at HEAD before the tag exists) is deterministic: two runs,
#      byte-identical output.
# scripts/check-flatpak.sh still exercises the full install + boot path on
# release builds.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT/packaging/flatpak/io.github.tuunanet.exoshelf.yml"

fail() {
  echo "check-flatpak-manifest: FAIL: $*" >&2
  exit 1
}

for tool in flatpak-builder jq git; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed (docs/BUILD.md 'Flatpak packaging')"
done

declared_version="$(jq -r .version "$ROOT/package.json")"

echo "check-flatpak-manifest: parsing the manifest with flatpak-builder"
flatpak-builder --show-manifest "$MANIFEST" >/dev/null ||
  fail "flatpak-builder cannot parse the manifest"

pinned_tag="$(grep -m1 -E '^[[:space:]]+tag: v' "$MANIFEST" | awk '{print $2}')" ||
  fail "manifest has no pinned tag"
[ "$pinned_tag" = "v$declared_version" ] ||
  fail "manifest pins $pinned_tag but package.json declares $declared_version"
pinned_commit="$(grep -m1 -E '^[[:space:]]+commit: [0-9a-f]{40}$' "$MANIFEST" | awk '{print $2}')" || true
if [ -n "$pinned_commit" ]; then
  # `commit:` is optional (packaging/flatpak/README.md). flatpak-builder
  # resolves the pinned tag and rejects a commit that differs from it, and
  # the tagged commit cannot contain its own SHA, so release manifests pin
  # the tag alone. When the field is present it must match the tag: the
  # same assertion the builder makes, made here so it fails on a pull
  # request instead of mid-release.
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
  # Tag-only pin: generate at the tag once it exists (the release build),
  # and at HEAD before it is cut, where HEAD carries the version the pin
  # names.
  pinned_commit="$(git -C "$ROOT" rev-parse -q --verify "refs/tags/$pinned_tag^{commit}" 2>/dev/null || git -C "$ROOT" rev-parse HEAD)"
fi

# Regenerate at the pinned commit (see scripts/package-flatpak.sh): a
# throwaway worktree when HEAD is elsewhere, fetching the single tag first
# when the clone is shallow and does not carry the commit.
head_commit="$(git -C "$ROOT" rev-parse HEAD)"
source_root="$ROOT"
worktree=""
if [ "$head_commit" != "$pinned_commit" ]; then
  worktree="$(mktemp -d)"
  if ! git -C "$ROOT" worktree add --detach "$worktree" "$pinned_commit" >/dev/null 2>&1; then
    git -C "$ROOT" fetch --depth 1 origin "refs/tags/$pinned_tag:refs/tags/$pinned_tag" >/dev/null 2>&1 ||
      fail "cannot obtain the pinned commit $pinned_commit (fetch of $pinned_tag failed)"
    git -C "$ROOT" worktree add --detach "$worktree" "$pinned_commit" >/dev/null 2>&1 ||
      fail "cannot check out the pinned commit $pinned_commit"
  fi
  source_root="$worktree"
fi
cleanup() {
  if [ -n "$worktree" ]; then
    git -C "$ROOT" worktree remove --force "$worktree" >/dev/null 2>&1 || rm -rf "$worktree"
  fi
}
trap cleanup EXIT

gen_json="$ROOT/packaging/flatpak/generated-sources.json"
cargo_json="$ROOT/packaging/flatpak/cargo-sources.json"
echo "check-flatpak-manifest: regenerating source JSONs at $pinned_tag (run 1)"
bash "$ROOT/scripts/gen-flatpak-sources.sh" "$source_root"
cp "$gen_json" "$gen_json.run1"
cp "$cargo_json" "$cargo_json.run1"
echo "check-flatpak-manifest: regenerating again (run 2)"
bash "$ROOT/scripts/gen-flatpak-sources.sh" "$source_root"
cmp "$gen_json" "$gen_json.run1" || fail "generated-sources.json is not byte-identical across runs"
cmp "$cargo_json" "$cargo_json.run1" || fail "cargo-sources.json is not byte-identical across runs"
rm -f "$gen_json.run1" "$cargo_json.run1"

echo "check-flatpak-manifest: OK (manifest parses, pins $pinned_tag, generation deterministic)"
