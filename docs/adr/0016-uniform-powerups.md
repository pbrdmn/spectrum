# 0016 — Uniform powerups (no tiers)

- **Status:** Accepted
- **Date:** 2026-12-24
- **Supersedes:** tiered values in ADR-0007

## Context

ADR-0007 defined bronze/silver/gold powerup tiers (5/10/20 s durations and
15/22/30-ball rapid bursts). Tiers made pickups unpredictable in fast LAN
rounds and added visual/state complexity. The author requested uniform,
predictable powerups, a fixed 10 s duration, unique per-type models, 3 s white
pulsing, 30 s respawns, online parity, and a revised four-type roster.

## Decision

- **No tiers.** `PowerUpEffect` has a single balance level; pickups and
  protocol snapshots carry no tier.
- **Uniform 10 s duration** (`GameConfig.powerup_effect_duration = 10.0`) for
  Cluster, Shield and Speed Boost.
- **Rapid Fire** keeps its 0.5 s cadence and 10 s exhausted cooldown with a
  fixed **20-ball** burst (`GameConfig.rapidfire_ball_count = 20`, ~10 s).
- **Roster (four types):**
  - **Cluster Fire** (`cluster`): 3 paintballs at once with horizontal spread
    (`cluster_spread_degrees = 8.0`), 10 s. Replaces ADR-0007's Scatter Fire.
  - **Rapid Fire** (`rapid`): as above.
  - **Shield** (`shield`): unpaintable; enemy balls ricochet keeping colour,
    10 s.
  - **Speed Boost** (`speed`): `speed_boost_multiplier = 1.35` movement speed,
    10 s; does not alter firing.
  - **Burst Fire is removed** from the roster and firing code.
- **Pickups**: fixed map pads (`map_info.powerup_points`); type is rolled
  uniformly at random on each spawn/respawn; collection replaces any active
  effect; **30 s respawn** (`powerup_respawn_delay = 30.0`).
- **Models & pulse**: Cluster = 3 spheres in a triangle; Rapid = 3 spheres in
  a vertical line; Shield = translucent torus; Speed = stacked chevrons.
  All models share the same scale and pulse white on a 3.0 s period.
- **Online (ADR-0014)**: the server owns pad state, timers, random rolls and
  active effects; it validates Cluster/Rapid fire modes, applies Shield to
  authoritative hit detection, mirrors effects to clients, and broadcasts
  `POWERUPS` snapshots in protocol v4. Clients render display-only pickup
  mirrors at the fixed pads and mirror the local effect for HUD/cosmetic fire.

## Consequences

- ADR-0007's mechanics (replace-on-pickup, shield ricochet, rapid exhaustion,
  server authority) remain; its tier tables and Burst/Scatter names are
  superseded.
- Solo and online share the same pickup models, timing and balance.
