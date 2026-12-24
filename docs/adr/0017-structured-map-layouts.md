# 0017 — Structured ship map layouts

- **Status:** Accepted
- **Date:** 2026-12-24
- **Extends:** ADR-0011 (2001-inspired ship maps)

## Context

The first two maps (`discovery`, `podbay`) are large open octagonal arenas.
The author asked for more levels with distinct interior layouts: narrow 3 m
corridors with 8×8 m function-specific rooms, a cargo warehouse with dense
box stacks and 3 m aisles, and a multi-floor deck linked by ramps.

## Decision

All maps keep the shared octagonal hull, vista and Forward+ atmosphere as
their outer envelope; new maps populate the interior differently and return
layout metadata (`rooms`, `corridors`, `aisles`, `levels`, `ramp_specs`,
`nav_nodes`, `nav_edges`) in `map_info`.

- **`habitat` — Habitat Deck:** 15 rooms (8×8 m clear, 3.4 m walls, 3 m
  doorways) arranged in a 5×3 grid with 3 m internal corridors and a 3 m
  perimeter corridor loop. Every room has a function and matching furnishings:
  3 crew quarters (bunks/lockers), galley (counters/tables), medical bay
  (beds/console), 4 work rooms (Command Bridge, Science Lab, Comms/Ops,
  Workshop), briefing room, recreation lounge, hydroponics planters, 2 cargo
  storage rooms and an armory. New paintable prop builders: `bunk`, `bed`,
  `counter`, `planter`.
- **`cargo` — Cargo Hold:** 7×5 grid of 5×5 m static crate-stack blocks
  (30 occupied stacks, 5 open loading bays) separated by exactly 3 m aisles
  in both axes; paintable crates, pods, lockers, lamps and an overhead visual
  gantry. Fixed powerup pads sit in the open bays; spawns sit at aisle
  intersections and perimeter lanes.
- **`decks` — Gantry Decks:** three levels at 0 / 3.2 / 6.4 m with a
  mezzanine ring around a central atrium, an upper bridge, and four 3 m-wide
  ramps (~27°) connecting lower↔mezzanine and mezzanine↔upper. Elevated
  floor slabs use `Ctx.add_floor_slab()` (collision on top and underside,
  footprint tagged `slab` so spawn/pad audits ignore it); railings guard the
  atrium. Lower-level lighting comes from under-deck fixtures.
- **Spawns/powerups:** structured maps provide curated 32 spawns spread
  across rooms/floors (pairwise separated, clear of cover) and 5 fixed
  powerup pads.
- **Bot navigation:** single-floor structured maps auto-build visibility
  edges between floor waypoints; `decks` uses explicit level/ramp edges.
  `Bot.set_nav_graph()` + `BotLoader.spawn_bots(..., nav_nodes, nav_edges)`
  route bots along the graph when direct line-of-sight steering is blocked
  or the target is on another floor. Open octagon maps keep the original
  direct AI.

## Consequences

- `test_arena` verifies room sizes/functions/furnishings, 3 m corridor and
  aisle clearance, multi-level ramp/headroom metadata, powerup pad clearance,
  batching/overlap audits and nav graphs for all maps.
- `test_bot_nav_maps` verifies graph pathing (including climbing ramps) and
  sustained bot movement on the three new maps.
