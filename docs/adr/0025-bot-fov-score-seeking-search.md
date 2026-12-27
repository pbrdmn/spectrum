# 0025 — Bot 170° FOV, highest-score targets, active search

- **Status:** Accepted
- **Date:** 2026-12-25
- **Extends:** ADR-0009 (bot design)
- **Supersedes:** target scoring / clumping guidance in ADR-0023

## Context

After the previous bot pass, bots held position at follow range (many appeared
idle), the FOV was 180°, target selection weighted distance/human preference
instead of score, and no-target behaviour was a loose wander without a clear
search plan.

The author asked for:
- a forward-looking **170° FOV**;
- among visible different-colour players/bots, a preference for the
  **highest score**;
- an explicit **searching strategy** when no suitable target is visible.

## Decision

- **Vision:** `GameConfig.bot_field_of_view_degrees` defaults to `170.0`.
  `_in_fov` keeps the horizontal forward half-angle check (±85°).
- **Target ordering:** visible, different-colour candidates are ranked by:
  1. higher `PlayerState.score`;
  2. human (`not is_bot`) on score ties;
  3. lower crowd-adjusted horizontal distance (current target receives the
     `bot_target_stickiness` distance discount).
  `_try_acquire_target` keeps the current target only when it remains visible
  and no candidate ranks strictly higher; it re-checks on
  `bot_target_refresh`.
- **Active hold:** within `bot_min_follow_range` on the same tier with clear
  line of sight, the bot moves on a tangent around the target
  (orbit-strafe, sign per bot id) while facing and firing. With no LOS it
  continues closing/navigating instead of holding.
- **Search:** when `_target_node == null`, `_wander`:
  - heads to a fresh `_last_seen_pos` first;
  - otherwise chooses nav nodes across any tier/map area (not the same point)
    and follows the nav path;
  - rotates facing continuously at `SEARCH_SCAN_SPEED` so the 170° FOV sweeps
    all directions. Open maps use the same scan plus arena-centre-biased
    movement.
- **Preserved:** layer-aware ramp nav, separation, attack-back/flee
  reactions, server target map + STATE `target_id`, and red-eye sync from
  ADR-0023.

## Consequences

- Bots now visibly move while searching and while holding at range.
- `test_bot_smarts` covers the 170° FOV, highest-score target choice (a
  higher-score bot beats a lower-score human, and vice versa), search
  movement/facing, orbit-hold, plus prior ramp/nav/remote-target/flee checks.
