# 0028 — Regular powerup roster, host defaults, username default

- **Status:** Accepted
- **Date:** 2026-12-27
- **Supersedes:** powerup roster/pool clauses of ADR-0016, ADR-0022 and ADR-0026

## Context

Playtesting produced four requested adjustments:

1. New hosts/servers should start on Random map with 0 bots.
2. The default player name should come from the computer username.
3. Double Jump and Magnetic were not good fits; Rocket Jump and Kamikaze
   should be regular powerups.
4. All powerups should appear on all maps instead of being map-specific.

## Decision

- **Host defaults:** `_open_host_setup()` resets the map selector to Random
  and the bots spinbox to 0. `ServerGame._selected_map_id` defaults to
  `"random"`; `bot_count` already defaulted to 0. Explicit `--map`, `--bots`
  or `SPECTRUM_MAP` still override. A menu host passes its selected values
  via server arguments.
- **Default name:** `GameFlow.default_player_name()` reads `USER`,
  `USERNAME` or `LOGNAME`, trims to 16 chars, and falls back to `"player"`.
  `GameFlow.player_name` and `Net.local_name` initialise from this unless a
  saved/persisted name or explicit test name exists.
- **Roster:** seven regular types on every map:
  `cluster`, `rapid`, `shield`, `speed`, `super_jump`, `rocket_jump`,
  `kamikaze`. Double Jump and Magnetic are removed from `PowerUpEffect`, pickup
  colour/model dispatch, HUD names, tests and spawn pools. Existing dormant
  magnet-ball movement hooks are unreachable without a Magnetic effect.
- **Rocket Jump:** 2.25× jump height (`rocket_jump_height_multiplier`) plus a
  forward launch (`rocket_jump_forward_boost = 3.5`) along the movement
  direction or facing, with a rocket-pack blast.
- **All-map pool:** `MapRegistry.powerup_pool()` returns the complete regular
  roster for every map; server fallback uses `PowerUpEffect.ALL_TYPES`. The
  metadata remains a list so a future host-side allowlist can still restrict
  it.
- **Respawn:** remains 5 s from ADR-0027.

## Consequences

- `test_menu` verifies Random/0-bot host defaults and username fallback;
  `test_results_auto_ready` verifies the dedicated server default;
  `test_vertical_powerups` verifies Rocket Jump, no Double Jump, and that all
  maps expose all seven regular powerups.
- Existing deterministic online/explosion/scale/vote tests now set an
  explicit map instead of relying on the old Discovery default.
