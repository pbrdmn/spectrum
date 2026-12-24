# 0019 — Lobby voting

- **Status:** Accepted
- **Date:** 2026-12-24
- **Extends:** ADR-0014 (online architecture)

## Context

Lobby settings were host-only. The author wanted non-host players to be able
to suggest changes to the map, round timer or bot count, with the lobby
voting democratically in a non-blocking bar: one active vote at a time,
30 seconds, 50% thresholds, Y/N keys, and a colour flash on the changed item
when a vote passes.

## Decision

- **Server authority:** the server owns the active vote (`_vote`), a
  monotonic vote id, ballots keyed by ws id, the 30-second deadline
  (`vote_seconds = 30`) and resolution. Protocol **v6** adds `VOTE_START`,
  `VOTE_CAST` and `VOTE_STATE`; `LOBBY_STATE`/`HOST_SETTINGS` carry the new
  `voting_enabled` flag.
- **Host setting:** `voting_enabled` defaults ON; host toggles it in the
  lobby, in the pre-host setup screen, or via `--voting=0|1` for dedicated
  servers. Disabled voting rejects suggestions and cancels an active vote.
- **Who can initiate / vote:** active non-host humans may initiate a
  suggestion for a different valid map, round choice, or bot count. All
  active human lobby players — host included — may vote and change their
  vote. Bots and spectators are not eligible voters.
- **Confirmation:** selecting a value opens a local confirmation in the
  bottom bar. **N** cancels without creating a vote. **Y** sends
  `VOTE_START`; the server creates the vote and records the initiator as YES.
- **Resolution:** only one vote at a time. The threshold is
  `ceil(active_human_players * 0.5)`. Reaching it with YES passes immediately
  and applies the setting; reaching it with NO fails immediately; otherwise
  the vote fails at the deadline. With two voters, one ballot is already 50%
  and resolves the vote. Ballot changes immediately re-check both thresholds.
- **Applying:** passing applies only the voted setting through the lobby
  settings path, reconciles bots/roster, broadcasts lobby state and beacon
  updates, and may arm the normal auto-countdown if everyone is ready.
- **Cancellation / roster changes:** host setting changes, countdown start,
  match start, voting being disabled, and leaving the lobby cancel an active
  vote. Disconnects remove a ballot and re-check thresholds; joiners during
  an active vote become eligible and receive the current snapshot.
- **UI:** bottom-centre vote bar with `mouse_filter = IGNORE` so it never
  blocks lobby controls. Shows confirmation, live tally, 50% requirement,
  remaining seconds, and a short PASSED/FAILED/CANCELLED result toast.
  Y/N keys are captured only while the online lobby is visible and no
  settings screen is open. A passed vote pulses the changed Map/Round/Bots
  control with a brief bright colour flash.

## Consequences

- Lobby changes can be proposed by guests without removing host control;
  the host can disable voting or override settings directly (which cancels
  the vote).
- Legacy `HOST_SETTINGS`/`LOBBY_STATE` payloads default `voting_enabled` to
  true, so existing host flows keep working.
- `test_lobby_vote`, `test_lobby_vote_ui`, `test_net` and `test_menu` cover
  the server rules, protocol v6, confirmation/keys, bottom bar, flash and
  host toggle.
