# Changelog

All notable changes to this project are documented here.

Versions follow the scheme in [ADR-0012](docs/adr/0012-versioning-and-compatibility.md):
**minor** = new features · **patch** = fixes only · **major** = breaking changes
(new builds not compatible with previous builds).

## [0.3.0] - 2026-12-20

Online play with lobbies (Phase 2) plus the gameplay/visual pass since 0.2.0.

### Added
- **Online multiplayer (ADR-0014)**: dedicated authoritative server
  (`scenes/server.tscn`; exported binary `export/linux-server/
  spectrum_server.x86_64`, or `godot --headless --path . res://scenes/
  server.tscn`) hosting an in-Godot RFC 6455 WebSocket server — no
  external deps, so browser clients can join. Lobby: join by
  name + address, live roster, READY toggle, explicit start, bot fill.
  Clients: mirrored roster rules for the HUD, streamed movement
  (20 Hz), streamed remote players, cosmetic local balls, server-side
  paint resolution, disconnect cleanup back to the menu. See
  docs/ONLINE.md. Net tests: loopback 9, end-to-end server 6,
  end-to-end client 6.
- Colour distribution UI: live pie chart (top right) and a filled
  stacked-area chart of colour share over the match on the results
  screen (sampled every 2 s).
- Reticle: drop-compensating ladder (dot + horizons narrowing down a
  stalk) for the ballistic drop.
- Golden-angle (Vogel) hue palette: the first players get a full
  spectrum of distinguishable colours (ADR-0008 amendment).

### Changed
- Aiming: shots launch straight at the crosshair point (no muzzle
  parallax); ballistic arc restored (gravity on, launch up-force off);
  gun stalks pitch with aim for players and bots.
- Bots: unstick logic frees corner-stalled bots in the ship deck's
  rooms (new bot-nav suite).

### Fixed
- Paint splats: flush on surfaces (raycast normals), shaped by impact
  (round head-on, oval when grazing), blob texture renders under the
  Compatibility renderer (alpha blend, not the ignored alpha scissor),
  never hang mid-air or past object edges, no shadow casting.
- Stacked-area chart bands no longer vanish when a colour is painted
  out mid-match (per-segment quads).
- Streak/bonus labels no longer draw over the dimmed results overlay.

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