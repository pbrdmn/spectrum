# 0018 — Hit recolour impact and 0.5 s colour lock

- **Status:** Accepted
- **Date:** 2026-12-24
- **Amends:** ADR-0006 (core rules — hit resolution)

## Context

Being painted is the core interaction of Spectrum, but the recolour was an
instant snap with a small head squish and red screen flash. Rapid multi-ball
hits from Cluster Fire or several players could also flip a victim's colour
back and forth within a few frames before the feedback was readable. The
author asked for a more impactful hit: a visible 0.5 s colour-change
animation, particle effects, glow/flash, and a 0.5 s window during which
the victim's colour cannot change again.

## Decision

- **Colour lock:** `GameConfig.paint_lock_seconds = 0.5`. On a valid hit,
  `MatchRules.resolve_hit()` records `victim.paint_locked_until = now + 0.5`
  and the hit result carries `lock_seconds`. A hit on a different-coloured
  victim still inside that window is invalid with `protected = true`: no
  score, streak, or colour change (the ball still splats). Same-colour and
  self hits remain ordinary invalid hits, not protection blocks.
- **Deterministic clock:** `MatchRules` owns a pure `_match_time` advanced
  by the authoritative loop (`ServerGame._physics_process` online,
  `Game._physics_process` offline) and by `advance_time()` in tests. Resets
  (`reset_colors`, `reset_match_stats`) clear every player's lock.
- **Hit impact presentation:** `PlayerModel.play_hit_impact(old, new,
  0.5)` crossfades the droid's pattern accent old→new over the window with
  a bright emission flash, an expanding fresnel glow shell and additive
  ring, a short-lived coloured `OmniLight3D`, a radial paint-droplet burst,
  and a silhouette punch. `Player.on_painted` and the online PAINT path both
  trigger it; the local HUD adds a paint-coloured splat-vignette flash of
  the same 0.5 s duration. Camera damage shake/FOV kick is slightly stronger.
- The visual duration follows `GameConfig.paint_lock_seconds` so the lock
  and animation stay aligned.

## Consequences

- Cluster Fire and multi-shooter focus fire cannot erase a fresh recolour
  instantly; each player can change colour at most every 0.5 s.
- Offline and online share the same rule and visual timing; the rule stays
  unit-testable without engine time.
- `test_match_rules` covers the lock window (blocked at 0.2 s and 0.49 s,
  allowed after 0.5 s, no score/colour change while locked); the droid rig
  and HUD tests cover the animated colour crossfade, glow/ring/light,
  particles and splash fade.
