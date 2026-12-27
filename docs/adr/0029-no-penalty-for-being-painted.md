# 0029 — No score penalty for getting painted

- **Status:** Accepted
- **Date:** 2026-12-27
- **Supersedes:** the −10 victim penalty in ADR-0006

## Context

Being painted cost the victim 10 points (floored at zero). The author asked
to remove negative points for getting painted.

## Decision

- `MatchRules.resolve_hit()` rewards the shooter exactly as before:
  `points_on_paint` (10) + streak bonus.
- The victim's score is **unchanged**. Only their `streak` resets and their
  colour changes / paint lock starts as before.
- `GameConfig.points_lost_on_hit` is removed.
- `victim_lost` stays in the `resolve_hit` result and binary `PAINT` message as
  `0` so the protocol layout and existing clients remain compatible.

## Consequences

- Player scores only ever increase (or reset at rematch); a painted player
  never loses points.
- `test_match_rules` (114 checks) verifies the unchanged victim score in
  single-hit, low-score, and streak-recycle flows and asserts `victim_lost`
  is 0.
