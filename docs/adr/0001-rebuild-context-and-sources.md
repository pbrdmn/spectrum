# 0001 — Rebuild context and sources

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The original *Spectrum* (Unity 2021.3 WebGL game, v1.0.2, by brd.mn) lost its
source code. Two reference builds survive in `Reference/` (gitignored):

- **2023-02-22** — offline build with *working* bot gameplay: title scene →
  arena with 9 bots. No networking.
- **2023-03-17** — an unfinished online refactor: added Photon PUN 2
  (`LobbyManager`, `ConnectToServer`, `GameTypeSelection`, `OfflineGameSettings`,
  `PlayerNameInput`) and a 5-scene flow, but the game scene's bot spawning was
  reset (0 bots) and gameplay regressed.

Both builds were reverse-engineered (UnityPy + Il2CppDumper): scene structure,
game classes, serialized constants, UI text, prefab layout, and the gameplay
flow were recovered. Key recovered constants include movement (speed 6, jump
force 8, jump cooldown 0.5 s, ground drag 5, air multiplier 0.2, look 40/20,
max slope 45°), bot AI (tracking range ~80, FOV 180°, line-of-sight checks,
idle 15 s), bot throwing (force 30, cooldown 3 s), power-up ring (32 colors,
radius 24–40), `gameOverDelay` (10 s), and a 32-player room cap.

## Decision

Rebuild the game from scratch rather than attempting to salvage the builds.
The reference builds serve as ground truth for gameplay feel, constants, and
flow; the original author confirmed/extended the rules that could not be
extracted from compiled code (scoring, streaks, powerups — see ADR-0006/0007).

## Consequences

- The recovered spec is encoded in ADR-0006…0009 and in config values, not
  hard-coded guesses.
- Values that were ambiguous in the builds are exposed as tunable settings.
- `Reference/` stays out of git (large binaries); its analysis lives in this
  ADR and the conversation history that produced it.