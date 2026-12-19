# 0003 — Server-authoritative architecture

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

Spectrum's outcomes (who is which color, scores, streaks, powerup effects,
game-over) must have a single source of truth to avoid desyncs and cheating.
The original build used host-based PUN with hand-rolled sync
(`IPunObservable` movement/color) — workable but fragile. Candidates:
P2P/rollback, host-based (listen server), dedicated server-authoritative.

## Decision

**Dedicated server-authoritative simulation.** The server (headless binary,
same project) runs ALL game logic:

- colors, scores, streaks, paint-hit resolution, powerup state, game-over
  detection, bots (server-owned AI).
- Paintball projectiles are spawned by fire intents but **simulated and
  collision-resolved by the server** — clients render replicated trajectories.
  This is the anti-cheat backbone: no client ever decides its own hits or
  scores.
- Clients are authoritative **only over their own player's movement**
  (position/rotation synced via `MultiplayerSynchronizer`-style replication,
  sanity-checked server-side; local prediction for responsiveness).
- Fire actions are intents: the server validates cooldown (3 s) and active
  powerup state before spawning a projectile.

The same code path powers offline mode: the game can run as a **listen
server** (a local player hosts + plays, no external connections).

## Consequences

- A server binary must be run for online play (LAN machine or VPS); see
  ADR-0005 for targets.
- Hit latency is bounded by one server round-trip — acceptable for a casual
  paintball game over WebSocket/TCP; tuning knobs (fire rate, projectile
  speed) absorb it.
- Server crash = match ends; graceful reconnect/rejoin handling is required
  (disconnects free colors and remove players from the board).