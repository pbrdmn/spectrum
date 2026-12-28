# ADR-0015: Curated high-contrast palette

- **Status:** Partially superseded by ADR-0032 (swatch contrast revision)
- **Date:** 2026-12-22
- **Supersedes:** ADR-0008 (golden-angle HSV wheel) — its hue mechanism

## Context

The golden-angle wheel gave mathematically even hue spacing, but at
saturation 1.0 every colour screamed at maximum chroma simultaneously:
in play the arena read as a clash of primaries, fighting the cinematic
direction (v0.9.0 workover: 2001-style greys, canopy, fog/glow). Even
spacing is not the same as *usable* separation — two fully-saturated
hues can be 45° apart on the wheel yet vibrate badly side by side, and
the wheel offered no control over lightness or chroma at all.

The author supplied a hand-picked 30-swatch candidate set (muted,
cinematic hues across the spectrum) and asked for the best-contrasting
playable subset, ordered so early joiners never stack similar colours.

## Decision

1. **Source**: the author's 30 swatches. Pure black/white candidates are
   excluded — unreadable as paint under the new lighting.
2. **Selection**: greedy max-min selection in CIELAB (ΔE*76): iteratively
   keep the swatch maximising the minimum distance to everything chosen.
   Result: **24 swatches**, minimum pairwise ΔE* ≈ 20.6.
3. **Order**: consecutive indices (join order fills lowest-free-first)
   are re-sequenced so adjacent palette entries maximise contrast
   (minimum adjacent ΔE* ≈ 23.6): back-to-back joiners never receive
   neighbouring blues.
4. **Naming**: 24 pinned names per index (station/astronomy flavour:
   dusk, apollo, lagoon, … lunar). Index→name mapping stays exact and
   collision-free in logs/UI, preserving the old invariant.
5. **Capacity**: `palette_size = max_players = 24`. Joins past the cap
   bounce with SHUT_DOWN (existing palette-exhaustion path); bot fill
   clamps naturally (BotLoader stops when colours run out). The extra
   authored spawn points simply go unused.
6. **UI integration**: ThemeKit centralises interface colours (accent =
   palette "zenith" #7be1f6). Player colours used as small text/chips go
   through `readable()` — dark swatches lighten toward white for
   RENDERING ONLY; splats and prop paints keep pure swatches. Filled
   bands use `contrast_ink()` (dark/light ink by band luminance).

## Consequences

- Every playable colour pair is perceptually distinct (pinned by
  test_match_rules: min pair ΔE ≥ 15, min adjacent ΔE ≥ 20, computed in
  Lab inside the suite).
- Rosters cap at 24; spawn table keeps 32 authored points headroom.
- The palette is data (`GameConfig.PALETTE_HEX`): swapping the whole
  scheme later is a table edit plus a rerun of the picker, not a code
  change.