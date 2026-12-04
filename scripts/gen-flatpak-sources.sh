#!/usr/bin/env bash
# Regenerate the Flathub manifest's generated source JSONs from the
# lockfiles of the CURRENT checkout (packaging/flatpak/README.md):
#
#   packaging/flatpak/generated-sources.json  <- pnpm-lock.yaml
#     (flatpak-node-generator, pnpm mode; the repo uses pnpm with
#     catalogs and overrides, so an npm-mode regeneration is not an
#     option)
#   packaging/flatpak/cargo-sources.json      <- sidecar/Cargo.lock
#     (flatpak-cargo-generator)
#
# Both generators are pinned to one flatpak-builder-tools commit below.
# The committed JSONs must match the tag the manifest pins: regenerate on
# the release commit before bumping the tag in
# packaging/flatpak/io.github.tuunanet.exoshelf.yml, never against a
# main-only lockfile (the deps bump that landed after v0.2.3 changes
# pnpm-lock.yaml).
#
# Tool install (uv; pipx works the same way):
#   uv tool install \
#     git+https://github.com/flatpak/flatpak-builder-tools@9d86d336a39b9af38b86f114b6ce5820fe260f91#subdirectory=node
# The cargo generator is a single script; this runner fetches it at the
# pinned commit and executes it with uv's ephemeral environment.
set -euo pipefail

TOOLS_REF="9d86d336a39b9af38b86f114b6ce5820fe260f91" # flatpak-builder-tools master, 2026-10-25
TOOLS_URL="https://github.com/flatpak/flatpak-builder-tools"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/packaging/flatpak"
# Optional checkout whose lockfiles are read (default: this one).
# scripts/package-flatpak.sh and check-flatpak-manifest.sh pass a worktree
# at the pinned tag's commit (or at HEAD before the tag exists), because
# the lockfiles drift on main between releases
# (packaging/flatpak/README.md).
SRC_ROOT="${1:-$ROOT}"

if ! command -v flatpak-node-generator >/dev/null 2>&1; then
  echo "gen-flatpak-sources: flatpak-node-generator not found. Install it with:" >&2
  echo "  uv tool install $TOOLS_URL@$TOOLS_REF#subdirectory=node" >&2
  exit 1
fi
if ! command -v uv >/dev/null 2>&1; then
  echo "gen-flatpak-sources: uv not found (needed to run the cargo generator)" >&2
  exit 1
fi

echo "gen-flatpak-sources: pnpm sources from pnpm-lock.yaml (source root: $SRC_ROOT)"
(cd "$SRC_ROOT" && flatpak-node-generator -o "$OUT/generated-sources.json" pnpm pnpm-lock.yaml)

echo "gen-flatpak-sources: cargo sources from sidecar/Cargo.lock"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "$TOOLS_URL/raw/$TOOLS_REF/cargo/flatpak-cargo-generator.py" -o "$tmp/flatpak-cargo-generator.py"
uv run --python 3.12 --with aiohttp --with tomlkit \
  python "$tmp/flatpak-cargo-generator.py" \
  "$SRC_ROOT/sidecar/Cargo.lock" -o "$OUT/cargo-sources.json"
