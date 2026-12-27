# 0022 — Ascent Spire and vertical-travel powerups

- **Status:** Partially superseded by ADR-0028 (Double Jump/Magnetic removed; all-map regular roster)
- **Date:** 2026-12-25
- **Extends:** ADR-0011 (ship maps), ADR-0016 (uniform powerups), ADR-0017 (structured layouts)

## Context

Vertical movement was limited to short ramps and two raised galleries. The
author asked for a new map with five platform heights, ramps, platforms and
jumping challenges, plus a level-specific set of powerups that make vertical
travel itself the mechanic.

## Decision

- **Ascent Spire (`spire`)** is a 19.4 m tall octagonal arena with five
  platform tiers at 0, 3.2, 6.4, 9.6 and 12.8 m. Four 4 m-wide, ~27° ramps
  connect adjacent tiers around a spiral; the ground deck is the fifth tier.
  Seven small jump-only pads climb a central shaft (1.8 m steps, above a
  normal jump but inside a double jump). 32 spawns and six fixed powerup pads
  cover every tier, and a ramp-only nav graph serves the bots.
- **Map-specific powerup pool:** `map_info.powerup_pool` is the single source
  of truth for pad rolls offline and online. Old maps keep the four core
  types; `spire` rolls only the four vertical types. Keeping this as metadata
  leaves a clear path to a future host-side enable list without changing the
  pickup protocol.
- **Double Jump** grants `double_jump_air_jumps` (default 1) extra mid-air
  boosts, reset only on landing, with the same jump impulse as a normal jump.
- **Super Jump** multiplies the grounded launch speed by `sqrt(3)`, giving a
  single jump at three times the normal apex height.
- **Magnetic** attaches when moving into a wall or ceiling. The surface
  normal becomes the player's local up and gravity points into the surface;
  movement is surface-relative, walls roll upward, ceilings become floors, and
  jumping applies velocity along the surface normal and detaches. Expiry or
  losing contact restores upright world gravity. Flat floors and ramps remain
  ordinary surfaces.
- **Kamikaze** blocks firing locally, for bots and on the server. Client and
  bot bodies become melee paintballs: server-authoritative proximity bumps
  call `MatchRules.resolve_hit()` and use the normal paint/broadcast flow.
  Active players leave a persistent `Splat` trail and render a full-body
  paint coat in their current paint colour.
- **Visuals:** Double Jump emits a small rocket burst beneath the droid;
  Super Jump emits a larger burst on leaving the ground; Magnetic emits
  contact-point sparks; Kamikaze coats body and head in paint blobs/shells and
  leaves the snail trail.
- **Online:** Protocol v8 adds a quaternion to `INPUT`/`STATE` so remote
  proxies (and their paint sparks/pose) replicate wall and ceiling
  orientation. Powerup snapshots include bot effects so remote clients show
  Kamikaze coats and trails.
- All vertical powerups share the existing 10 s duration, replace-on-pickup
  rule and 30 s pad respawn.

## Consequences

- Powerups remain single-active-effect; Double Jump and Super Jump do not
  stack, and Magnetic cannot be combined with the extra air jump. This keeps
  vertical tuning predictable.
- `test_arena` covers all five platform heights, ramp links, jump pads, pool
  and nav metadata; `test_vertical_powerups` covers jump physics, magnetic
  traversal/expiry, Kamikaze firing/melee/trail, models and pool; and
  `test_online_spire` covers online pooling, orientation and Kamikaze rules.
