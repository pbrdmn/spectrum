# 0008 — Color system

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

"Every player starts with a unique colour, equally spaced around the colour
spectrum." The reference builds suggest a fixed 32-color scheme
(`PowerUpLoader.numberOfColors = 32`, `ConnectToServer.maxPlayersPerRoom =
32`), with colors generated via HSV.

## Decision

- A fixed palette of **32 equally-spaced colors**: `color[i] = Color.from_hsv(i / 32, 1, 1)`
  (saturation/value may be tuned; hue spacing is the invariant).
- Each player/bot is assigned a **unique palette color by join order**
  (deterministic: the server assigns the lowest unused index).
- When a player leaves or is removed, their color index is freed for reuse.
- Mid-match joiners receive the next free color.
- The palette size (32) and the room cap (32 players) are linked config
  values; the palette regenerates if the cap changes.
- The ColorBoard UI shows per-color player counts (as in the original).

## Consequences

- Color assignment is server-side and deterministic — no two clients ever
  disagree about who is which color.
- HSV generation keeps the palette resolution-independent; no color assets.
- `ColorIndex(color)` mapping (original: `GameManager.ColorIndex`) is a
  palette lookup used by the ColorBoard and hit resolution.

## Amendment (2026-12-20): golden-angle hues + distribution charts

Author feedback: with linear hue steps (`i / 32` = 11.25 deg apart) and
lowest-free-index assignment, the first players got a NARROW slice of the
spectrum (8 players = hues 0-79 deg) — similar colors side by side, hard to
tell apart.

- Hue spacing becomes the **golden angle** (Vogel spiral):
  `hue(i) = frac(i * 0.6180339887498949)`. Consecutive palette indices land
  as far apart as possible on the hue wheel, so the first players already
  cover the full spectrum of distinguishable hues. Uniqueness and the
  32-color cap are unchanged; the invariant is now "well-spread hues",
  not "linear spacing".
- The ColorBoard becomes a **live pie chart** of the color distribution
  (slice angle = share of players per color), updated as players are
  painted into other colors.
- The results screen gains a **line chart** of each color's share of the
  players over the match, sampled every 2 s by the game scene.