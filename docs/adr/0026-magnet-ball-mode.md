# 0026 — Magnet-ball contact mode

- **Status:** Superseded by ADR-0028 (Magnetic powerup removed from roster)
- **Date:** 2026-12-27
- **Supersedes:** ADR-0024's rotating-body / top-level-camera design
- **Extends:** ADR-0022 (Ascent Spire powerups)

## Context

The rotating-body Magnetic mode kept an oriented capsule, `up_direction`
changes, a carried tangent frame and a top-level camera view. That created
corner snags, body-relative controls that disagreed with the view, and a
camera anchor that followed the rotating frame. The chosen replacement is a
sphere-contact "magnet ball" model.

## Decision

- **Sphere collider:** on magnetic attachment, `PlayerController` swaps the
  walking capsule for a `SphereShape3D` (radius `0.5`, centre `0.5 m`) that
  matches the droid's ball body. Detaching restores the capsule. Both shapes
  share the player-origin bottom; ceiling detach nudges down `0.3 m` so the
  capsule top clears.
- **Upright root and camera:** the player root never rolls onto surfaces and
  `up_direction` remains world-up. The normal camera rig is untouched; mouse
  look yaws the root and pitches the pivot with no 80° clamp.
- **Contact driving:** `_surface_normal` is the only contact orientation
  state. Gravity is disabled while attached; tangential acceleration is
  combined with `MAGNETIC_STICK_SPEED` along the contact normal. Support is
  verified by a ray from the ball centre along the normal; corner transitions
  are detected from world-only slide collisions moving into a different
  normal. Initial ceiling/wall attach snaps the sphere to exact contact by
  raycast.
- **View-relative controls:** `WASD` is based on camera look forward/right
  projected onto the contact tangent. If the camera points straight into the
  surface, forward/back uses `_magnetic_heading`, initialised from the old
  contact normal projected onto the new face (`floor→wall = up the wall`,
  `ceiling→opposite wall = down the wall`) and updated from view projections.
- **Visual tilt only:** `PlayerModel.set_magnetic_contact()` tilts the model
  around its ball centre so the droid appears attached. Aim and body-roll
  math use the model's own world basis so the head/gun still converge on the
  world crosshair. Network input streams this visual quaternion while
  magnetic so remote clients see the tilted droid.
- **Sparks:** the contact spark emitter is repositioned each tick to the
  sphere's actual contact point (`centre - normal * radius`) and oriented
  along the normal.

## Consequences

- Magnetic no longer allocates/reorients a capsule or modifies collision
  `up_direction`; corners and detach paths are simpler.
- Traversing 270° requires steering the view toward where the player wants to
  go, while surface headings remain available when looking straight into a
  face. `test_vertical_powerups` drives this with explicit view turns and
  checks collider swap, root/camera uprightness, model tilt, contact sparks,
  zero-g hold, jump view continuity, and free look.
