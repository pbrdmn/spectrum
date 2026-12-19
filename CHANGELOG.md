# Changelog

All notable changes to this project are documented here.

Versions follow the scheme in [ADR-0012](docs/adr/0012-versioning-and-compatibility.md):
**minor** = new features · **patch** = fixes only · **major** = breaking changes
(new builds not compatible with previous builds).

## [0.2.0] - 2026-12-20

The offline vertical slice: the game is playable end to end against bots.

### Added
- Core gameplay: CharacterBody3D movement (tuned jump: ~1.5 m apex, snappy
  fall), first/third-person cameras, paintball projectiles with pooling,
  paint/score/streak rules engine (116 unit checks).
- Bots: vision/LOS/track/follow AI with lock-on eye tell (black → red),
  hunting wander (seek last seen, drift to arena heart, face travel
  direction), ring/map spawn points.
- Powerups (ADR-0007): burst / rapid / scatter / shield × bronze/silver/gold,
  replace-on-pickup, shield ricochet keeping color, map-placed spawners.
- Map 1 (ADR-0011): retro-sci-fi ship deck — enclosed deck, cross hallways,
  four rooms, ramp + overpass, emissive light strips, module-kit layout.
- HUD: scoreboard, color board, streak display + bonus flashes, powerup
  indicator, color-tinted reticle, pause overlay, game-over results with
  PLAY AGAIN / MAIN MENU, version label.
- Offline flow: main menu (spectrum-lettered title, bot count ±, PLAY,
  disabled ONLINE placeholder), GameFlow autoload, menus release the cursor.
- Dalek-style forward eye; local player's own eye hidden in first person.
- 1 s fire cooldown (ADR-0006 amendment, author request).
- Test suites: rules 116, player smoke 17, bot smoke 10, powerups 26,
  match flow 6 — all headless.

### Known backlog
- Bot navigation in enclosed rooms: bots can corner-stall / lose re-acquisition
  (probe evidence); needs waypoint or unstick logic. Match convergence with
  idle humans is slow until this lands.
- Online multiplayer (Phase 2), cosmetics, decals/splatter visuals, audio.

## [0.1.0] - 2026-12-19

### Added
- Godot 4.7.2 project scaffold (GDScript, Compatibility renderer, web-first).
- Placeholder main scene that displays the configured game version.
- Architecture Decision Records — 13 initial ADRs in `docs/adr/` covering
  rebuild context, engine choice, network architecture, transport, delivery
  targets, gameplay rules, powerups, color system, bots, player model &
  visual layers, retro-sci-fi maps, versioning, and the ADR practice itself.
- Versioning mechanism: `application/config/version` in `project.godot`,
  this changelog, and git tags per version.
- Export presets: Web, Linux desktop, Linux dedicated server.

[0.1.0]: https://github.com/brdmn/spectrum/releases/tag/v0.1.0