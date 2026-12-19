# 0007 — Powerup system

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The reference builds contained a `PowerUp`/`PowerUpLoader` pair (a ring of 32
rotating colored pickups, `quantity = 10`, `powerUpDelay = 10 s`) whose
collected behavior could not be recovered from compiled code. The original
author specified the intended design.

## Decision

Powerups spawn at fixed spawner points in the arena (respawning on a delay),
are collected on touch, and **replace** any currently active powerup
(pickup-up-new starts the new effect's duration fresh; no stacking).

**Types**

| Type | Effect |
|---|---|
| **Burst Fire** | Each shot fires 3 paintballs with a short delay between them |
| **Rapid Fire** | Cooldown drops to 0.5 s for a burst of balls, then a longer **10 s exhausted cooldown** |
| **Scatter Fire** | Each shot fires 3 paintballs at once with a small horizontal spread |
| **Shield** | Player cannot be painted; enemy paintballs **ricochet off, keeping their color** (they can still paint other players) |

**Tiers** — bronze / silver / gold:

- Burst, Scatter, Shield: effect lasts **5 s / 10 s / 20 s**.
- Rapid Fire: tier sets the ball count — **15 / 22 / 30 balls** at 0.5 s
  cooldown, each followed by the 10 s exhausted cooldown.

All powerup state is server-authoritative (ADR-0003): the server tracks the
active effect, its remaining duration, and validates fire actions against it.

## Consequences

- Visual layers communicate active effects (shield bubble, muzzle styles,
  HUD timer) — see ADR-0010.
- Ricochet physics: shielded hits reflect the ball with its color intact;
  ricocheted balls can paint others (intended chaos, capped by ball lifetime).
- Spawn rates/tiers are config values for tuning.