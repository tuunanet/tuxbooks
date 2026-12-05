# ADR 0022: The strict snap ships with the Chromium sandbox disabled

Status: accepted
Date: 2026-12-05
Decides: the `exoshelf-strict` snap launches with `--no-sandbox` (the
renderer runs without Chromium's sandbox, inside strict confinement), the
classic snap remains the renderer-sandboxed store entry, and the strict
entry publishes through the store's automated path with no classic review
Relates to: ADR 0020 (classic confinement, D3/D5), ADR 0021 (the
self-distribution precedent for parallel store entries), `docs/RELEASE.md`
(Snap specifics), bd tuxbooks-6g1.7

## Context

ADR 0020 rejected strict confinement on paper: strict bans setuid, so
`chrome-sandbox` cannot ship, and Chromium's renderer sandbox then needs
unprivileged user namespaces, which Ubuntu 23.10+ gates behind AppArmor.
Phase 1 of the strict experiment (PR #497) built the variant anyway - a
core24 base with staged libraries and no helper - with a probe designed to
fail closed: no `--no-sandbox`, so a sandbox-less Chromium aborts at boot
instead of running unsandboxed.

The probe measured the answer on the maintainer's Ubuntu 26.04 host (snapd
2.78): `FATAL:sandbox/linux/services/credentials.cc:131] Check failed: . :
Permission denied (13)`. The strict AppArmor profile does not grant user
namespace creation, and Chromium died rather than run unsandboxed -
sandbox-or-stop, the criterion the grilling session set. Peer evidence
agrees: the Joplin snap ships `--no-sandbox` under strict.

Meanwhile the store's gate structure is now measured, not assumed. The
classic snap passed every automated check and was rejected solely by the
classic-confinement manual-review requirement (run 47499654923, ADR 0020
D5). Strict snaps do not trigger that review, and `--no-sandbox` is a
runtime flag the store's automated path does not gate on.

## Decisions

### D1. The strict snap launches with --no-sandbox

`snap-strict/snap/snapcraft.yaml` wraps the payload binary in a launcher
that prepends the flag, and deletes `chrome-sandbox` (strict bans setuid,
and the sandbox never consults it). The renderer consequently runs without
Chromium's isolation, holding the app's whole authority.

### D2. Strict confinement still bounds that authority

`--no-sandbox` removes the renderer-to-browser-process layer, not
confinement: the snap-level AppArmor profile and interface set (desktop,
x11, wayland, opengl, network, network-bind, home) bound everything the app
can touch, a renderer exploit included. Two project mitigations sit on top.
Documents parse in the Rust worker behind its own landlock+seccomp sandbox
(ADR 0001), and EPUB scripts open inert (the security corpus asserts it),
so the renderer's exposure to untrusted content is limited by design.

### D3. The classic snap stays the renderer-sandboxed entry

`exoshelf` (classic) keeps its SUID helper and working renderer sandbox and
remains the security-canonical store entry; `exoshelf-strict` is a parallel
review-free entry. Both list under the title ExoShelf, and the catalog,
reader, and sidecar payloads are identical. Publishing stays edge-first
with deliberate stable promotion (ADR 0020 D4), through the Snap Store
publish workflow's `snap-name` input and a snap-scoped credential.

### D4. The decision is reversible by one probe run

The scaffolding (recipe, gates, probe) is built so a retest is flipping the
launcher's flag and running `just snap-install-strict`. If snapd starts
granting user namespaces to strict snaps, the flag comes back off and this
ADR gains an update; until then, re-litigating the confinement is noise.

## Rejected alternatives

1. **Ship `--no-sandbox` without an ADR.** The flag changes the security
   story ADR 0020 exists to protect; recording the trade is the whole
   point of the sandbox-or-stop criterion.
2. **Wait for snapd's userns story to change before doing anything.**
   Unbounded timeline. The scaffolding makes a retest cheap either way, so
   waiting trades the review-free path today for nothing in return.

## Consequences

- Renderer exploits against the strict snap hold the app's snap-constrained
  authority; the Chromium layer provides nothing there. Users picking
  between the two entries trade renderer isolation (classic) for process
  confinement plus review-free availability (strict).
- The classic snap's review request (bd tuxbooks-6g1.3) remains necessary
  and unchanged; this ADR does not touch it.
- The first `exoshelf-strict` upload is itself the last unverified claim:
  the store's automated path is expected to accept it (peers publish this
  way), and an edge upload is cheap and reversible.
- A revived namespace-sandbox path (a snapd or interface change) retires
  D1, and this ADR gains an Update section, following ADR 0021's pattern.
