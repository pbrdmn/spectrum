# 0033 — Cumulative match scores and host score reset

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Each match's results screen showed only that round's points. The author
asked for consecutive matches to accumulate a **Total Score** alongside a
signed **Match Score** (`+300`), with totals formatted with thousands
separators (`3,000`), the results heading changed from "GAME OVER!" to
"MATCH OVER!", and a host/server **RESET SCORES** control with a UI
confirmation prompt.

## Decision

- **Server state:** `PlayerState.total_score` starts at `0`. At match end
  (`ServerGame._end_match`) `MatchRules.commit_match_scores()` folds each
  player's current `score` into `total_score` once before building the
  `MATCH_OVER` snapshot. `reset_match_stats()` clears per-match stats only,
  so totals survive rematches/lobby cycles for the lifetime of the server
  process; new states/players/bots start at zero.
- **Protocol v11:** roster rows and `MATCH_OVER` standings carry
  `total_score` as `i32`. A new host-only `RESET_SCORES` client→server
  message requests the reset. Servers accept it only from the host while in
  the lobby (not during countdown/active play), then zero all match and
  total scores for humans and bots and broadcast the updated roster.
- **Results UI:** `GameHUD` displays `MATCH OVER!`, a fixed header row with
  `PLAYER / MATCH SCORE / TOTAL SCORE`, match values as signed `+X` with
  comma grouping, and total values grouped with commas. Results remain
  sorted by current match score for winner/standings purposes.
- **Host UI:** a **RESET SCORES** button appears in the connected lobby for
  the host only, disabled while countdown is locked. Pressing it opens a
  `ConfirmationDialog` ("Reset every player's match and total scores to
  zero?") with Reset Scores/Cancel; only confirming sends `RESET_SCORES`.
- **Offline:** local match end calls `commit_match_scores()` so the results
  column shows the round's total; offline scene reloads start a fresh
  session unless a future session store is added.

## Consequences

- Totals are session-scoped by design: restarting the server clears them,
  as does the confirmed host reset. Disconnecting/leaving drops that
  player's state, while bots reused across rounds keep their totals.
- `test_match_rules`, `test_results_scroll`, `test_results_auto_ready`,
  `test_net` and `test_menu` pin the behavior and formatting.
