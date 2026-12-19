# 0006 — Core gameplay rules

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The original author specified the rules that could not be extracted from the
compiled reference builds. These rules are canonical; implementation and
automated tests must follow them. Any change requires a superseding ADR and a
minor version bump (ADR-0012).

## Decision

**Colors & teams**

- Every player/bot starts with a unique color from an equally-spaced palette
  (see ADR-0008).
- Being hit by a paintball of a different color repaints the player: they take
  the shooter's color and join the shooter's team.
- Hits between players of the same color have **no effect** (no points, no
  streak change, no repaint).

**Scoring** (score never goes below 0)

| Event | Points |
|---|---|
| Paint a player (different color) | **+10** |
| Get painted | **−10** |
| Streak 3 (3 consecutive paints, never painted) | **+50** |
| Streak 5 | **+100** |
| Every 10th consecutive paint (10, 20, 30, …) | **+500** |

- A streak counts consecutive paints without getting painted; **getting hit
  resets the streak to 0**.
- The 3 and 5 bonuses occur only in the first cycle; the +500 bonus repeats
  every 10th consecutive paint thereafter.

**Weapons**

- Players and bots share **one cooldown** between paintball shots.
  (Reference build: 3 s — `BotThrowing.cooldown = 3`.)
- Powerups modify firing behavior temporarily (see ADR-0007).

> **Amendment (v0.2.0):** cooldown reduced 3 s → 1 s at the author's request
> for pacing. Bots share the player cooldown, so bots also fire at 1 s.
> The recovered 3 s value remains documented above for reference.

**Match**

- No time limit. The match ends when **all remaining players are the same
  color**.
- Results screen shows final scores; the winner is the highest score
  (ties broken by … highest streak, then earliest achieved — tunable).
- After results, players return to the lobby; the server can start another
  match immediately.
- Bots fill empty slots (configurable count) in both offline and online
  matches (see ADR-0009).

## Consequences

- All values live in a central config (ScriptableObject-style resource /
  exported constants), tunable without code changes.
- Score clamping at 0 and streak-cycle logic are explicit test cases.