<img width="1344" height="756" alt="spectrum_title_transparent" src="https://github.com/user-attachments/assets/bc2cc07a-f11f-4f64-92f6-3d3fcaa209eb" />

# Spectrum

> More fun than watching paint dry

A LAN-party paintball arcade game for desktop and web. Every player starts
with a unique colour from the colour spectrum. Shoot paintballs to paint
other players — whoever gets hit joins the shooter's colour. The match ends
when one colour remains or the round timer runs out. Score comes from
painting opponents, with streak bonuses at 3, 5 and every 10th paint.

This repository is a ground-up rebuild of the original 2023 Unity WebGL game,
based on reverse-engineered reference builds (see ADR-0001).

## Current status — v0.23.0

The game is playable end-to-end, solo or on a LAN:

- **Engine:** Godot 4.7.2 (GDScript)
- **Primary target:** Desktop Forward+ (Windows and Linux)
- **Secondary target:** Web (Compatibility renderer)
- **Dedicated server:** optional Linux headless build
- **Session size:** designed for LAN parties of 4–10 players, up to 24 players
  and bots; external voice chat; no accounts, matchmaking or in-game pause

### Gameplay

- **Colour conversion:** hit players adopt the shooter's colour; points are
  scored per paint and lost when painted (ADR-0006, ADR-0008).
- **Round flow:** lobby with host controls, automatic 3 s countdown as soon
  as everyone is ready (host can force-start with ready players and move
  unready players to spectators). Each countdown number appears on a
  full-screen paint splat over the UI, then the splat slides down off screen
  to reveal the game. Timed or unlimited rounds, results and standings, then
  rematch from the lobby.
- **Maps:** five 2001-inspired ship interiors with persistent paint splats:
  *Discovery Deck* and *EVA Pod Bay* (large open octagons), *Habitat Deck*
  (15 function-furnished 8×8 m rooms linked by 3 m corridors), *Cargo Hold*
  (dense crate-stack warehouse with 3 m aisles) and *Gantry Decks* (three
  deck levels at 0/3.2/6.4 m linked by four 3 m ramps around a central
  atrium). Structured maps include bot nav graphs.
- **Bots:** shared BB-8 droid AI with target acquisition, firing and
  waypoint-graph routing through rooms, aisles and ramps. Solo play and
  online lobby bot-fill support 0–23 bots (bots count as ready participants
  for auto/host start), and bot count changes update the lobby roster
  immediately.
- **Powerups:** four uniform 10 s pickups with unique models and a slow 3 s
  white pulse, spawning at fixed map pads with random types and 30 s respawns:
  cluster fire (3-ball spread, 3-sphere triangle), rapid fire (20-ball burst,
  3 spheres in a line), shield (ricochet, torus) and speed boost (+35%
  movement, chevrons). Solo and online share the same system; the server owns
  pads and effects online (ADR-0016).
- **Droid avatars:** rolling 1 m BB-8-style sphere body with a sliding 0.3 m
  domed head, fixed eye and paintball gun, player-colour patterns, hit
  pulses, recoil and target-telling eye colour.
- **Movement feel:** players and bots accelerate and decelerate with
  momentum, glide briefly on release, and have a subtle third-person camera
  lag under acceleration. Jump height is trimmed, the rolling droid keeps its
  spin while airborne, and landings use a springy camera dip/rebound plus a
  droid squash-and-settle scaled by fall speed.
- **Cameras:** first-person by default; **V** toggles an over-the-shoulder
  third-person view (behind, right and above the droid). The crosshair is the
  canonical aim point — head, eye and gun converge on it, with light head
  smoothing between near and far targets and spring-arm wall avoidance.
- **Presentation:** stylized Forward+ lighting/atmosphere, ballistic
  paintball meshes, impact bursts and splat decals, procedural/recorded SFX,
  animated main menu backdrop, transparent title art and a full
  app/Windows/Web icon set.
- **HUD:** selectable crosshairs (**X** cycles refined T-drop, plus, dot and
  none, remembered across rematches), hitmarker, damage flash, scoreboard,
  live colour pie chart, round timer, powerup indicator and transient
  streak/bonus notifications. Game-over results keep title, chart and action
  buttons fixed while long player score lists scroll in their own panel.
  **TAB** toggles the info panels; **V** toggles the camera.

### Online / LAN play

- **Host from the client:** main menu **HOST** opens host setup (name,
  server name, port, map, round timer and bots), spawns a local headless
  server child process (same executable), and joins it as host — bots alone
  are enough to start a match.
- **Joining:** main menu **JOIN** opens the LAN browser (UDP discovery on
  port 8002, favourites/recents, direct `ws://host:8001` connect) and lobby.
  Mid-match joiners enter as spectators (promoted on return to the lobby)
  and spectator HUD never shows a crosshair.
- **Settings screen:** main menu **SETTINGS** persists display/quality
  (window mode, VSync, quality presets Low–Ultra, render scale, MSAA,
  shadows/SSAO/fog/glow), audio (Master/Music/SFX), default crosshair,
  Scores/Info HUD visibility (default ON, first TAB hides it) and camera
  view (first/third person). In-game shortcuts **V**, **X** and **TAB**
  update and save the same settings.
- **Ports:** TCP/WebSocket 8001, auto-incrementing through 8010 if busy;
  LAN discovery UDP 8002.
- **Authoritative server:** match rules, paint/hit resolution, roster,
  scoring, timer, bot AI and paintball simulation live on the server; clients
  mirror roster/state and simulate cosmetic visuals.
- **Networking cadence:** server broadcasts one shared binary `STATE` frame
  per 60 Hz physics tick; clients stream `INPUT` per tick with a timestamped
  snapshot interpolator (50 ms delay, capped extrapolation, teleport snap) for
  remote players and bots. Protocol v3 carries the client aim target so
  server-authoritative muzzle origin, shot direction and head aim match the
  crosshair.
- **Dedicated server:** optional Linux server build with LAN advertising,
  first-client host promotion and CLI flags for port, discovery port, server
  name, map, round length, bot count and mode.

See [docs/ONLINE.md](docs/ONLINE.md) for host/join details and server flags.

## Controls

| Input | Action |
| --- | --- |
| **W A S D** / arrow keys | Move |
| Mouse | Look / aim |
| Left mouse button | Fire |
| **Space** | Jump |
| **V** | Toggle first-person / over-the-shoulder third-person camera |
| **X** | Cycle crosshair style: T drop → plus → dot → none |
| **TAB** | Show/hide info HUD (score, colour chart, version) |

Menus are mouse-driven; clicking in a match captures the mouse (useful after browser pointer-lock loss), and the cursor is released on the results screen.

## Documentation

- [Architecture Decision Records](docs/adr/) — design decisions and rationale
- [Online play](docs/ONLINE.md) — hosting, LAN discovery, dedicated server
  and round rules
- [Changelog](CHANGELOG.md) — what shipped, per version

## Development

Requires [Godot 4.7.2](https://godotengine.org) (GDScript build).

```sh
# Import/verify the project headlessly
godot --headless --import --path .

# Run the game from source
make run
# or: godot --path . res://scenes/bootstrap.tscn

# Run the dedicated server from source
make run-server

# Run the full headless test suite (rules + all test scenes)
make test

# Build all export targets (Web, Linux, LinuxServer, Windows when templates exist)
make build
# or individual targets: make web | linux | windows | server
```

Test scenes cover rules, smoke/main loop, arena/maps, player model rig,
interpolation, third-person camera + aim convergence, HUD notifications,
movement momentum and landing bounce, network/protocol, menu, arena mirror,
props, splat surfaces, match flow, results score scrolling, bots, navigation
across structured maps, powerups, lobby auto-start, countdown splat overlay
and lock, online host/client, online powerups, explosions, scale and host LAN
integration.

The `Reference/` directory holds the original 2023 WebGL builds used to
recover the game's design; they are analyzed, not built (gitignored).
