# 0010 — Player model and visual layers

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The reference build's players were robot-ish primitive assemblies (Body,
Head, Antenna+Sphere, Backpack, Thighs, Feet). The original author describes
the intended look as "mostly pills with an eye stalk and a paintball gun
stalk", colored by the player's current color, and wants the model to become
"a little more interesting visually in layers" — confirmed as **both
reactive game-state visuals and cosmetic attachment layers**.

## Decision

**Base model (Phase 1)** — 100% Godot primitives, zero external assets:

```
Player (Node3D)
├─ Body       → CapsuleMesh ("the pill"), carries the current color
├─ EyeStalk   → thin cylinder + sphere eye; pupil/eye tracks aim direction
│               (and for bots, the tracked target — visible lock-on)
├─ GunStalk   → aims where the camera points; holds a simple gun assembly
└─ Layers     → attachment sockets + effects node
```

- **Color = state:** one shared material *instance* per player tints
  body/stalks; on paint, the whole model re-tints (the original's
  `EntityColor.avatarParts` idea, cleaner).
- **Reactive layers** (built in Phases 1–3; they are gameplay feedback):
  - accumulating **paint splatter** on the body each time the player is hit,
    plus splat decals where balls land (body + floor + walls);
  - **shield bubble** while shielded (translucent, player-colored);
  - **muzzle effects** per firing mode (single / burst / scatter / rapid);
  - **streak aura** intensifying at 3 / 5 / 10+ streaks.
- **Cosmetic layers:** Back / Head / Hand / Aura attachment sockets exist
  from day one; cosmetic items (hats, backpacks, antennas, flags) snap on
  later, possibly streak/achievement-unlocked. Nothing cosmetic is built in
  Phase 1 — the sockets are the commitment.
- Bots keep the simpler silhouette (ADR-0009).

## Consequences

- Tiny build size, instant visual iteration, no asset pipeline.
- Material instancing per player: 32 players × shared meshes = cheap.
- Splatter accumulation makes each match visually unique ("the arena paints
  itself") and communicates hit history.