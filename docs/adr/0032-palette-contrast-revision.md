# 0032 — Palette contrast revision

- **Status:** Accepted
- **Date:** 2026-12-28
- **Amends:** ADR-0015 (curated palette)

## Context

The ADR-0015 palette met its pairwise separation floor but included seven
very pale swatches (L* up to 91) and several near-duplicate blue/purple and
pink pairs. On the light-grey droid body those pale swatches washed out, and
in play/lobby some colours read as almost the same.

## Decision

Keep 24 swatches and the 24 pinned names in their join-contrast indices, but
replace `GameConfig.PALETTE_HEX` with a revised curated set designed in
CIELAB with these constraints:

- every swatch sits in a medium, saturated range (L* ≈ 24–70) so nothing is
  washed out or near-black;
- every swatch has at least ΔE* 30 contrast against the light-grey droid
  base (`PlayerModel.BASE_GREY`);
- pairwise separation is at least ΔE* ≈ 26 (raised from 20.6);
- adjacent join-order indices remain high-contrast (min ΔE* ≈ 39);
- the 24 names retain their semantic character (zenith is cyan, apollo gold,
  midnight deep blue, etc.).

`ThemeKit.ACCENT` follows the revised **zenith** swatch (`#3cb8cc`).

## Consequences

- `test_match_rules` now enforces min pair ΔE ≥ 24, min adjacent ΔE ≥ 30,
  L* between 22 and 74, and base-body contrast ΔE ≥ 30.
- Palette indices and names remain 24 in count, so roster capacity, spawn
  behaviour and protocol colour indices are unchanged.
