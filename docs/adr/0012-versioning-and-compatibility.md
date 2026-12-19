# 0012 — Versioning and network compatibility

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The author wants game versions tracked per revision: start at v0.1.0;
**minor** bumps for new features, **patch (fix)** bumps for fixes only,
**major** bumps for breaking changes (new builds not compatible with previous
builds). With dedicated servers and LAN play, mixed-version clients and
servers will eventually meet — compatibility must be explicit.

## Decision

**Scheme** (semver-style):

- Start at **v0.1.0**.
- New features → minor bump (v0.2.0, v0.3.0, …).
- Fixes only → patch bump (v0.1.1, v0.1.2, …).
- Breaking changes (incompatible builds — network protocol, save format,
  persisted state) → major bump.

**Where the version lives:**

1. `project.godot` → `application/config/version` (Godot-native; window
   title/debug).
2. `CHANGELOG.md` — per-version entries; rule-affecting versions reference
   their ADR.
3. **Git tags** — every versioned revision is tagged (`v0.1.0`, …) so any
   build is reproducible.
4. **In-game display** — version string in the menu corner (and results /
   credits), so players can report their build.

**Network compatibility handshake:** on connect, client and server exchange
version strings. The server **refuses clients whose major version differs**
(minor/patch mismatch: proceed, log a warning). Configurable to warn-only.

**Version ↔ plan mapping (proposal):**

| Version | Milestone |
|---|---|
| v0.1.0 | Phase 0 — scaffold, ADRs, versioning mechanism, exports verified |
| v0.2.0 | Phase 1 — offline vertical slice (gameplay, bots, powerups, map 1, base model + reactive layers) |
| v0.3.0 | Phase 2 — online multiplayer (WebSocket, lobby, dedicated server, LAN/desktop) |
| v0.4.0 | Phase 3 — presentation (menus/results, SFX, touch controls, cosmetic layer set #1) |
| v0.5.0 | Phase 4 — deploy (web + desktop + server binaries, hosting/wss) |
| v0.6.0+ | Phase 5 and beyond — tuning, new maps, new features |

## Consequences

- Every milestone is a tagged, changelogs-documented build.
- Servers self-protect against incompatible clients; players see their
  version in-game.
- The workflow bumps version + changelog + tag at each milestone — part of
  every phase's definition of done.