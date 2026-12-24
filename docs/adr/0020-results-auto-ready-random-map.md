# 0020 — Results auto-ready countdown and Random map option

- **Status:** Accepted
- **Date:** 2026-12-24
- **Extends:** ADR-0014 (online architecture), ADR-0011/0017 (maps)

## Context

After a round ended, every online player had to manually click READY/LOBBY
on the results screen before the next lobby countdown could start, which
broke the pace of LAN sessions. The author asked for a 30-second results
countdown that auto-readies players to keep games flowing, plus a
**Random** map option that loads a different random map each round,
especially across auto-ready chains.

## Decision

- **Results auto-ready:** `ServerGame.results_auto_ready_seconds` defaults to
  **30** (CLI `--results-auto-ready-seconds`, 0 disables). `_end_match`
  records `_results_auto_ready_end_ms`, includes `auto_ready_seconds` in
  `MATCH_OVER`, and broadcasts a 1 Hz results countdown via
  `COUNTDOWN {seconds, results: true}` (protocol **v7**).
- When the deadline expires with the lobby not reopened, the server calls
  `_auto_ready_from_results()`: sets `_lobby = true`, promotes spectators,
  marks every active player ready, sends each active client `LOBBY`, sends
  lobby state/roster, sends `COUNTDOWN {seconds: -1, results: true}`, and
  calls `_maybe_auto_countdown()` so the normal all-ready countdown starts
  the next match automatically.
- Any manual `RETURN` (host LOBBY or guest READY) before expiry reopens the
  lobby and cancels the pending auto-ready timer. Starting a match clears it.
- `GameHUD` shows `AUTO-READY IN N...` on the results overlay, synced from
  `MATCH_OVER` and results `COUNTDOWN` messages and ticking locally between
  server updates. The menu ignores results-flagged countdown messages.
- **Random map:** `MapRegistry.RANDOM_ID = "random"` with `choices()`,
  `is_choice()`, `display_name()` and `random_map(exclude)`.
  Host setup, host lobby and guest vote selectors use `choices()` (Random
  first). The server keeps `_selected_map_id = "random"` as the host choice;
  `_ensure_selected_map()` resolves it to a concrete map excluding
  `_last_played_map_id`, and `_start_match()` records the played map.
  Host settings and votes accept `random` as a map choice; lobby/beacon
  labels show **Random** while selected. Random rounds therefore pick a
  different concrete map on every start, including auto-ready chains.

## Consequences

- Online rounds chain automatically after 30 seconds unless someone clicks
  READY/LOBBY sooner; spectators are promoted each round.
- Protocol v7 clients understand `MATCH_OVER.auto_ready_seconds` and the
  results flag on `COUNTDOWN`; older builds are rejected by version check.
- `test_results_auto_ready` covers countdown fields, auto-ready return,
  next-match arming, manual cancellation, Random voting and different maps
  on consecutive rounds; HUD/menu tests cover the countdown label and Random
  selector entries.
