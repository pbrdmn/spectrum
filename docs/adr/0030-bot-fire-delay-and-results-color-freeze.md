# 0030 — Bot opening fire delay and frozen results colours

- **Status:** Accepted
- **Date:** 2026-12-27
- **Amends:** ADR-0009 (bot combat timing) and ADR-0014/0020 (online results)

## Context

Two playtest issues were reported:

1. A results screen showed `GAME OVER!` with every scoreboard swatch in the
   winner's colour, but two bots standing in the arena still displayed their
   different starting colours.
2. Bots began shooting immediately at the start of a match; they should hold
   fire for 5 seconds first.

The colour mismatch came from the online results sequence. `_end_match()`
snapshots the final standings into `MATCH_OVER`, then restores each player's
starting colour for the next round and broadcasts the updated roster. The
server kept broadcasting `STATE` during results, and `STATE` rows carry the
current (now reset) colour. Clients guard the mirrored rules from that reset
during results, but `_apply_state()` also called `PlayerModel.set_color()`
for every remote bot, repainting the visible bots back to their starting
colours.

## Decision

- **Server:** stop broadcasting `STATE` once `_match_over_logged` is set; the
  results screen uses the `MATCH_OVER` snapshot and frozen scene. State
  streaming resumes with the next match.
- **Client:** ignore `STATE` frames after `_match_over` (both in the message
  dispatch and at the top of `_apply_state()`), so an in-flight frame cannot
  overwrite the final mirror or remote model colours.
- **Bot fire delay:** add `GameConfig.bot_initial_fire_delay = 5.0`.
  `Bot.setup()` and `Bot.reset_for_match()` initialise `_fire_delay` from it;
  `_ai_think()` counts it down and `_maybe_fire()` returns early while it is
  positive. Bots can still acquire targets, turn their eye red, chase and
  orbit during the grace period. `ServerGame._start_match()` calls
  `reset_for_match()` on reused bot nodes so every round starts with a fresh
  5-second window.
- Offline matches spawn fresh bots each round, so `setup()` covers them.

## Consequences

- Results screens keep final match colours on every model, matching the
  scoreboard and colour-share chart.
- Bots provide a 5-second opening grace period for players to orient, and
  every rematch gets the same delay.
- `test_bot_smoke` verifies the delay and delayed first paint;
  `test_online` verifies no `STATE` frame follows `MATCH_OVER`.
