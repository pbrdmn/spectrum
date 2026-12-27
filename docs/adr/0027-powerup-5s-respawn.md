# 0027 — Five-second powerup respawn

- **Status:** Accepted
- **Date:** 2026-12-27
- **Supersedes:** the 30-second respawn clause of ADR-0016

## Context

Powerups took 30 seconds to return after collection, which made the arena feel
sparse during testing, especially around the new Ascent Spire pads.

## Decision

- `GameConfig.powerup_respawn_delay` defaults to **5.0 seconds**.
- The same `config.powerup_respawn_delay` is used by offline
  `PowerUpSpawner` and by `ServerGame`'s authoritative pad respawn timer; no
  protocol change is needed because the delay is config-owned, not sent in
  snapshots.
- Initial pad spawning stagger (`0.5–2.0 s`) is unchanged.
- All other powerup rules (10 s effects, replace-on-pickup, map-specific
  pools) remain from ADR-0016/0022.

## Consequences

- `test_powerup`, `test_match_rules` and `test_online_powerups` assert the
  5-second timer.
