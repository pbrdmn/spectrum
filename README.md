<img width="1344" height="756" alt="spectrum_title_transparent" src="https://github.com/user-attachments/assets/bc2cc07a-f11f-4f64-92f6-3d3fcaa209eb" />

# Spectrum

> More fun than watching paint dry

Spectrum is a fast, colourful LAN-party paintball arcade game built around a simple, chaotic idea: every player starts a match in their own unique colour, and every paintball you land paints another player into your colour. As colours spread and players get converted, the arena becomes a shifting battlefield of colour — and the round ends the moment only one colour remains, or when the clock runs out. Players score points for painting opponents and earn streak bonuses for painting three, five and every tenth opponent in a row; getting painted no longer removes points.

The project is a ground-up rebuild of a 2023 Unity WebGL game, reconstructed from original builds and design notes documented in the Architecture Decision Records. It is designed first and foremost for a group of friends on a LAN: a host can create a game from inside the client, other players join in seconds, and a dedicated server build is available for anyone who wants a machine to host in the background.

## Current state — v0.44.0

The game is playable end to end, from a bots-only session through full online LAN matches across six maps. It runs on Godot 4.7.2 with GDScript. Desktop Forward+ is the primary target (Windows and Linux), with an optional Web build using the Compatibility renderer and an optional Linux headless dedicated server. A session is tuned for LAN parties of roughly four to ten players, supports up to twenty-four players and bots, and deliberately keeps voice chat external and avoids accounts, matchmaking or an in-game pause screen.

### How a match plays

Once the lobby is ready, the countdown appears as a compact paintball-impact splat slightly larger than each number — three, two, one — and each splat slides down the screen before the final splat clears away to reveal the arena. Every player begins in a different colour and tries to cover as much of the roster as possible. A hit converts the target to the shooter's colour with an animated 0.5 s flash, glow, ring, coloured light and paint-droplet burst, resets the victim's streak and awards the shooter points; for those 0.5 seconds the victim's colour is locked and further hits cannot repaint them again. A streak of three, five or every tenth paint grants a bonus. The round ends when everyone shares one colour or the timer expires, and the results screen shows final standings beside a colour-share history chart. Long standings scroll inside their own panel so the chart and rematch buttons stay on screen.

Players are BB-8-style droids rather than humanoid avatars: a one-metre rolling sphere body with a selectable head that pivots around the body centre to track your aim, a fixed eye and a paintball gun that always clears the body. The sphere rolls from actual movement, keeps its spin through jumps, and squashes and rebounds when landing. Movement uses momentum with soft acceleration and a short glide on release, whereas bots use the same controller and movement rules as human players.

The results screen is titled **MATCH OVER!** and lists each player’s **Match Score** as a signed value such as **+300**, followed by a cumulative **Total Score** with thousands separators (e.g. **3,000**) across consecutive matches in the same server session. Totals start at zero when the server starts, persist across rounds and rematches, and are folded into the total once at match end. The host can use **RESET SCORES** in the lobby (with a confirmation prompt) to zero every player’s match and total score.

Droids can be customised with a **HEAD** silhouette inspired by classic Star Wars-style droids — Random (default), Dome, GNK-style rounded **Cube**, battle-droid **Mohawk**, astromech flat-topped **Plate**, mouse-droid **Wedge**, astromech **Canopy**, probe-droid **Antenna**, royal **Crown** and **Birthday Cake** (a frosted two-tier cake with glowing candles) — and a **BODY** livery shared by the head and body: Random (default), Circles, Checkerboard, Racing Stripes, Digital Camo, Chevrons, Hex Grid or Splatter. Random selections resolve deterministically from the player id so every online client sees the same head and livery. Every head keeps the single forward eye and paintball blaster in the same aiming rig, and Kamikaze’s full-body paint coating adapts to the chosen head shape. Head and body choices persist alongside the player name, sync to every client in online matches, and can be changed from the **STYLE** button beside the player name inputs or from the connected lobby. The **BOT STYLE** popup shows a draggable 3D preview that orbits when dragged, with `< Head >` and `< Body >` arrows and a palette colour-preview slider (defaulting to the player’s lobby colour; it does not change their assigned match colour).

The camera defaults to first person, and **V** toggles an over-the-shoulder third-person view positioned behind, to the right and above the droid. The crosshair is the single source of aim truth: the camera's centre ray picks the target, and the droid's head, eye and gun converge on that point with slight smoothing between near and far hits. In spectator mode the crosshair is intentionally hidden.

### Maps

There are six 2001-inspired ship interiors, each with persistent paint splats and its own layout. *Discovery Deck* is a bright, white-panelled centrifuge atrium with a central monolith and raised galleries. *EVA Pod Bay* is a darker hangar with a Jupiter vista, EVA pods and gantry catwalks. The structured maps explore different interiors: *Habitat Deck* packs fifteen 8×8 m function-furnished rooms — crew quarters, galley, medical bay, bridge, labs, workshop, briefing room, lounge, hydroponics and storage — around 3 m corridors; *Cargo Hold* fills a bay with dense crate stacks separated by 3 m aisles and open loading bays; *Gantry Decks* stacks three levels at 0, 3.2 and 6.4 m linked by 3 m ramps around a central atrium; and *Ascent Spire* rises through five platform heights at 0, 3.2, 6.4, 9.6 and 12.8 m. Four wide spiral ramps connect every tier, while seven small jump-only pads zig-zag up the central shaft as a vertical skill route. The 19.4 m hull leaves headroom for super jumps from the crown deck.

### Powerups

Fixed map pads spawn powerups whose type is rolled at random from the full regular roster on every map, on every spawn and respawn. Each type has a distinct model that slowly pulses white on a three-second cycle, and collected pads return after five seconds. **Cluster Fire** throws three paintballs in a spread and is modelled as three spheres in a triangle; **Rapid Fire** fires a twenty-ball burst on a half-second cadence before a ten-second exhausted cooldown, modelled as three spheres in a line; **Shield** makes a player unpaintable and ricochets incoming balls, represented by a translucent torus; **Speed Boost** raises movement speed for ten seconds and uses stacked chevrons; **Super Jump** reaches triple jump height from the ground with a large rocket blast; **Rocket Jump** reaches 2.25× jump height plus a forward launch with a rocket-pack blast; and **Kamikaze** disables firing, turns the player into a melee paintball with a full-body paint coat and leaves a persistent snail trail of paint on the floor.

Double Jump and Magnetic are no longer in the roster. All seven regular powerups appear on every map, last ten seconds with no tiers, and replace any active effect. Online, the server owns pad state, timers, rolls and effects (including Kamikaze bumps), while clients mirror pickups and effects visually.

### Bots and online play

Bots use the same droid rig and movement controller as players. They acquire targets by line of sight within a field of view, chase and fire with ballistic compensation (after a 5-second match-start grace period before their first shot), wander when idle, and use a per-map waypoint graph on the structured maps to follow aisles, doorways, ramps and stacked platforms. Ascent Spire bots resolve nav nodes by floor layer, so they take ramps instead of walking under platforms; online bots can target both humans and other bots. Bots look through a forward-facing 170-degree FOV and rank visible different-colour targets by highest score first (humans win score ties, then less-crowded/closer targets). With no visible target, a bot actively searches by patrolling nav points across tiers while sweeping its facing through 360 degrees. At follow range it orbit-strafes while shooting instead of standing still, and it keeps closing when line of sight is blocked. Nearby bots steer apart. A bot that is targeted by another bot attacks back when it can see the attacker or flees to a far waypoint when line of sight is blocked. The server tracks every bot's current target and streams its id in state, so clients turn that bot's eye red while it is locked on. In online lobbies the host chooses how many bots fill the match, and bots count as ready participants when deciding whether a match can start.

The main menu is built around paint-splat-shaped **HOST**, **JOIN**, **SETTINGS** and **QUIT** buttons. Unselected splats are dark paint; the active panel’s splat and the hovered/focused splat light up in one vivid paint colour each — cyan, gold, pink and green respectively. Hosting spawns a local headless server process using the same executable and joins it as host; new host/server setup defaults to **Random** map and **0 bots**, while the player name defaults to the computer’s login username unless a saved name exists. The host controls the server name, port, map, round timer and bot count, and can start with bots alone. Joining opens a LAN browser with automatic UDP discovery, favourites, recent servers and direct address entry, and mid-match joiners enter as spectators until the next lobby. The normal lobby flow waits until every active person is ready and then arms the countdown automatically; the host can also force-start with the ready players, moving anyone who is not ready to spectators for that round.

In the lobby, non-host players can suggest a different map, round timer or bot count. Selecting a suggestion opens a confirmation; **Y** starts a 30-second vote (counting as the initiator's YES) and **N** cancels before any vote exists. The vote bar sits at the bottom of the screen without blocking the lobby, and all active human players — host included — vote or change their vote with **Y/N**. The first side to reach 50% of active humans resolves the vote immediately (YES passes, NO fails), running out the 30 seconds fails it, only one vote can run at a time, and a passed vote flashes the changed control in colour. The host controls a server-level **Allow player votes** setting (on by default) and can disable suggestions entirely.

After a match ends, the online results screen counts down from 30 seconds and then auto-readies every active player back into the lobby, where the all-ready countdown starts the next match automatically — manual LOBBY/READY still works sooner. The map selector includes **Random**, which keeps the setting on Random and loads a different random ship map each round, including consecutive auto-ready rounds.

Networking runs at 60 Hz aligned to physics ticks. The server broadcasts one shared binary state frame per tick, and clients send input once per tick with snapshot interpolation on remote players and bots. The server is authoritative for match rules, hits, colours, scores, roster, timer, bots, paintballs and powerups, including Cluster/Rapid firing, Shield ricochets, Kamikaze bumps and full player orientation streaming. Roster rows carry each player’s head and livery selection, and lobby style changes are broadcast to all clients. The protocol is binary WebSocket over TCP 8001 (automatically trying 8001–8010 if busy), with LAN discovery on UDP 8002. A dedicated server build can be run directly with CLI options for port, discovery port, server name, map, round length, bots, mode and countdown duration.

### Interface and settings

The in-game HUD shows a colour-tinted crosshair, hitmarker, paint-coloured splat-vignette damage flash, transient streak and bonus notifications, a powerup indicator, a round timer, a live colour-share pie chart and a colour-coded scoreboard. **X** cycles the crosshair between a refined ballistic-drop “T”, a plus, a single dot and none; **TAB** toggles the score and colour panels, which are visible by default and hide on the first press. Results show standings, the colour history chart and fixed action buttons.

The **SETTINGS** screen from the main menu persists preferences to disk and applies them live. Display options include **Resolution** — Auto (detect display), 720p or 1080p — plus windowed, fullscreen and exclusive fullscreen modes with a dedicated Fullscreen toggle, VSync, quality presets from Low to Ultra, render scale, anti-aliasing, and toggles for shadows and other lighting effects. Auto resolution picks the largest 16:9 window fitting the usable display; presets clamp to smaller displays, and fullscreen uses the native display resolution. Audio has separate master, music/ambient and sound-effect volume sliders. Gameplay options cover the default crosshair, score/info HUD visibility and first- or third-person camera view. Changes made in the settings screen stay in sync with the in-game shortcuts **V**, **X** and **TAB**, so toggling your camera or crosshair in a match also updates the saved preference for future rounds.

Pressing **ESC** in a match opens a compact settings overlay without pausing the game. It exposes only settings that can be changed mid-game — Resolution, Window Mode, Fullscreen, V-Sync, audio volumes, crosshair, score HUD and camera view — while the match continues behind it with local movement/look/fire locked. Press ESC or **CLOSE** to return and recapture the mouse, or **LEAVE GAME** to return to the main menu (hosts with connected guests get the existing end-session confirmation). Menu-only quality and effects settings are hidden mid-game.

### Presentation

The visual style leans into stylised retro-futurism: clean panel-lined ship architecture, cold station lighting, a starfield and a banded gas giant beyond the hull, and bright paint splats that persist across the arena and tint the props they hit. Paintballs are simple glowing spheres without trails, with impact bursts and splat decals doing the visual storytelling; a repainted droid flashes in its new colour with a glow shell, expanding ring and radial paint spray. The soundscape uses generated audio assets for firing, splats, hits, jumps, landings, pickups and round starts, with an ambient loop and positional 3D sound for events in the world. The main menu uses the transparent Spectrum title art over a slowly flowing, colour-shifting paint backdrop, and the same square “S” emblem serves as the application, Windows and web icon.

## Controls

| Input | Action |
| --- | --- |
| **W A S D** / arrow keys | Move |
| Mouse | Look / aim |
| Left mouse button | Fire |
| **Space** | Jump |
| **V** | Toggle first-person / over-the-shoulder third-person camera |
| **X** | Cycle crosshair: T drop → plus → dot → none |
| **TAB** | Show/hide scores and info HUD |
| **ESC** | Open/close in-game live settings overlay (does not pause; includes LEAVE GAME) |
| Mouse in menus | Click buttons; click in a match to capture the cursor |

Menus are mouse-driven, and the cursor is released on the results screen and in spectator mode.

## Documentation and development

The [Architecture Decision Records](docs/adr/) explain the project's major design choices, and [docs/ONLINE.md](docs/ONLINE.md) covers hosting, LAN discovery, dedicated-server flags and round rules. [CHANGELOG.md](CHANGELOG.md) tracks what shipped in each version.

Development requires [Godot 4.7.2](https://godotengine.org). The project can be imported and run directly from source, and the Makefile wraps the common tasks:

```sh
# Import/verify the project headlessly
godot --headless --import --path .

# Run the game or a dedicated server from source
make run
make run-server

# Run the full headless test suite (rules + all test scenes)
make test

# Build all export targets (Web, Linux, LinuxServer, Windows when templates exist)
make build
# or one target: make web | linux | windows | server
```

The headless test suite covers rules, the main-loop smoke test, arena and map validation, the player droid rig, bot head/livery customisation and preview, snapshot interpolation, third-person camera and aim convergence, HUD notifications, movement and landing feel, results scrolling, settings and hotkeys, menus, bots and structured-map navigation, powerups, lobby flow and countdown overlay, online host/client and powerup integration, explosions, scale testing and client-hosted LAN integration.

The `Reference/` directory holds the original 2023 WebGL builds used to recover the game's design; they are analysed for reference and are not built by the project (gitignored).
