# 0023 — Bot nav-layer awareness, target awareness and spacing

- **Status:** Accepted
- **Date:** 2026-12-25
- **Extends:** ADR-0009 (bot design), ADR-0014 (online architecture), ADR-0022 (Ascent Spire)

## Context

Ascent Spire exposed three bot issues:

1. `Bot._nearest_nav_node()` used raw 3D distance. Ground spawns often chose a
   node on a raised platform, so bots walked under platforms and never used
   ramps. A timed re-path from mid-ramp could also select the ramp’s bottom
   node and send the bot back down.
2. Bots only searched the `players` group and cast to `Player`. Server-side
   human proxies are `RemotePlayer`, so online bots could not target humans;
   offline bots used pure nearest-target selection.
3. There was no separation steering, no target-crowding penalty, and offline
   bot spawns consumed the first N spawn points (clumping them on the ground
   tier).

## Decision

- **Layer-aware navigation:** nearest-node selection prefers nodes within the
  bot’s current floor band (`|dy| <= 0.9 m`), with a vertical-weighted
  fallback. Active nav paths are preserved while the goal is unchanged and
  only re-path when the path is empty or the goal moves more than 2.5 m.
- **Target group:** both `Player` and `RemotePlayer` join `player_targets`.
  Bots accept any node exposing `player_state`, so server bots can target
  human clients. `Bot.get_target_id()` exposes the current target state id.
- **Target scoring and stickiness:** bots preference-score humans
  (`bot_human_target_multiplier = 0.80`), penalise crowded targets, keep the
  current target at a stickiness discount, and re-evaluate visible targets on
  `bot_target_refresh` (0.8 s).
- **Reactions:** if another bot targets this bot, it switches to that attacker
  when the attacker is visible and otherwise flees for `bot_flee_seconds` to
  a far same-layer nav node.
- **Separation and spawn spread:** bots blend a separation vector from
  nearby same-tier bodies into their movement. `BotLoader` uses
  `SpawnPicker.assign` when there are enough points, distributing bots across
  the full spawn set.
- **Server-known targets:** `ServerGame` keeps `_bot_targets` (bot state id →
  target state id) and includes `target_id` in each bot’s `STATE` row
  (protocol v9). Clients call `PlayerModel.set_eye_targeting(target_id >= 0)`
  on remote bots, showing the red lock-on eye whenever the bot has a target.

## Consequences

- `test_bot_smarts` proves ground-spawn node selection, an actual Spire climb
  to 12.6 m, human preference, remote-proxy targeting, attack-back/flee and
  separation.
- `test_online_spire` proves the server records the target and a client turns
  the remote bot eye red/clears it. Protocol v8 clients are rejected by the
  version bump.
