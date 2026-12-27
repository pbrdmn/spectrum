# 0024 — Magnetic surface-frame traversal and independent view

- **Status:** Superseded by ADR-0026 (magnet-ball mode)
- **Date:** 2026-12-25
- **Extends:** ADR-0022 (Ascent Spire powerups)

## Context

The first Magnetic implementation rotated the player body and camera together,
kept a gravity component into the surface, and stopped surface transitions at
simple wall/ceiling contacts. The author asked for gravity to be disabled,
the contact surface to become the driving point, the player’s view to stay
fixed, the 80° camera pitch limit removed, and the ability to follow walls,
ceilings and onto the opposite wall (270° transitions).

## Decision

- **Contact-frame movement:** on initial magnetic contact, the body rotates
  by the shortest arc from its old up vector to the contact normal. On every
  subsequent corner contact, the same shortest-arc quaternion rotates the
  whole tangent frame (`old_basis`), so local forward/right continue around
  the corner. This supports floor → wall → ceiling → opposite wall and
  onward. Initial attachment still only triggers on walls/ceilings; once
  attached, any adjacent face reached while moving is followable.
- **Gravity disabled:** `_magnetic_tick` never applies `_gravity`. Movement
  is tangential acceleration plus a small constant `MAGNETIC_STICK_SPEED`
  into the contact surface for adhesion/contact detection. Releasing input
  leaves the player held to the surface; jumping sets the normal velocity
  away from the surface and detaches.
- **Independent camera:** the first magnetic attach captures the camera
  pivot's world basis and sets the pivot `top_level` so it no longer inherits
  body roll. The pivot position follows the droid's contact frame; its
  orientation is updated only by mouse look. Mouse yaw pre-multiplies around
  world-up and pitch post-multiplies around camera-local right, with no 80°
  clamp. On detach/jump/expiry the view is decomposed back into an upright
  body yaw and camera-local pitch so the view does not jump. The visual
  droid head keeps its existing ±80° rig limit.
- **Bots:** the same body-frame mechanics work without a camera rig; bots
  restore facing from their pre-magnetic forward when detaching.

## Consequences

- `test_vertical_powerups` covers a real wall→ceiling→opposite-wall corridor,
  camera-basis preservation across the 270° roll and jump detach, zero
  gravity drift, and free-look past the old 80° limit.
- Normal movement, V camera toggling, third-person rig, aiming, network
  orientation streaming, and jump/expiry detach continue to work.
