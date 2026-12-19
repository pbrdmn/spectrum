# 0011 — Maps: retro-sci-fi ship interiors, modular kit

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The reference arenas were flat planes with cube cover. The original author
wants: simple maps first, complexity added in layers; retro-sci-fi,
spaceship-inspired themes — hallways, rooms, no doors; **walls white/light,
floors and ceilings medium grey**; maps may have multiple levels, ramps, and
overpasses.

## Decision

**Look:** retro-sci-fi ship interior. Walls white/light, floors and ceilings
medium grey, built from primitives (BoxMesh walls/floors/ceilings, rotated
boxes for ramps) plus a few simple procedural panel textures. Accent lighting
via **emissive strip materials** (retro light panels) rather than many
real-time lights — cheap on the web Compatibility renderer, and the
environment stays neutral so player colors are the only saturated elements.

**Modular kitbash system:** maps are assembled from reusable primitive
modules — wall panels, corners, hallway segments, room pieces, ramp pieces,
platform/overpass pieces, ceiling panels, light strips, pillars — each with
shared materials and per-module box colliders. A map = a scene of placed
modules + markers (spawn points, powerup spawners) + a small config (name,
layout data). **Maps are data, not code**: adding maps never changes game
logic.

**Progression layers:**

- **Map 1 (Phase 1):** single ship deck — a few connected rooms and
  hallways, mostly flat, one ramp. Enclosed (no doors = openings are gaps
  between modules); the hull is the boundary.
- Later: more decks/rooms → multi-level layouts with overpasses and ramp
  connections → longer hallways with sightline breaks → themed variant maps.
  The map *system* supports multiple levels/ramps/overpasses from the start.

**Engine handling:** emissive strips + modest ambient lighting; stuck-player
recovery; `SpringArm3D` camera collision for third-person view in tight
hallways; slope handling from the recovered movement constants (45° max
slope); powerups read as supply crates/energy cells in rooms; paint splatter
accumulates on white walls and grey floors during a match.

## Consequences

- Close-quarters hallway pacing differs from the original's open plane —
  sightlines, corridor widths, and spawn distribution get a tuning pass.
- Neutral palette = strong color contrast for gameplay-critical info.
- New maps are authoring work (module placement), not engineering.