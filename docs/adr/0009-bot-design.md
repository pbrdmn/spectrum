# 0009 — Bot design

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The Feb-2023 reference build had *working* bot gameplay (the later build's
refactor regressed it). Its `TrackPlayer`/`BotThrowing` scripts and serialized
values were recovered and define the intended bot behavior.

## Decision

- Bots **fill empty slots** in both offline and online matches; the count is
  configurable (original offline settings: min 2, max 32, default 10).
- Bots are **server-owned** (ADR-0003): simulated entirely server-side and
  replicated to clients like any player entity.
- **AI ported from the reference build:**
  - Vision: tracking range ~80, field of view 180°, line-of-sight raycasts,
    `idleTime` ~15 s before re-acquiring; track/follow states with min-follow
    range and follow speed.
  - Combat: same 3 s cooldown as players; throw force ~30, up-force ~1;
    bots fire at their current target when in range/LOS.
  - Movement: the shared movement system (ramps, slopes, jumps) — bots use
    the same physics as players.
- **Visual differentiation:** bots keep the simpler demo silhouette
  (ADR-0010) so they read instantly as NPCs; the eye-stalk points at the
  bot's current target, making lock-on visible.
- Bot difficulty (accuracy, reaction time, spread) is tunable config; the
  recovered values are the baseline.

## Consequences

- Bot count per match is a lobby setting (and offline setting).
- Bots never cheat or desync (server-owned); their paintballs resolve with
  the same server-authoritative pipeline as players'.
- In online matches, bots keep the lobby from stalling when fewer humans
  than the slot count are present.