# Changelog

All notable changes to this project are documented here.

Versions follow the scheme in [ADR-0012](docs/adr/0012-versioning-and-compatibility.md):
**minor** = new features · **patch** = fixes only · **major** = breaking changes
(new builds not compatible with previous builds).

## [0.44.0] - 2026-12-28

### Added
- **Cumulative Total Score:** each server player/session state now tracks a
  `total_score` starting at zero. At match end `commit_match_scores()` folds
  the round score into the total once; `reset_match_stats()` resets current
  match stats while keeping totals intact across consecutive matches.
  `MATCH_OVER` standings and roster rows carry `total_score`.
- **Host RESET SCORES:** a host-only lobby control with a confirmation prompt
  (`Reset every player's match and total scores to zero?`). It sends the new
  validated lobby-only `RESET_SCORES` message; the server zeroes match and
  cumulative scores for all humans and bots and rebroadcasts the roster.
- **Results table:** fixed **PLAYER / MATCH SCORE / TOTAL SCORE** headers;
  match scores format as `+300` (`+1,250`), totals with thousands separators
  (`3,000`). Results heading is now **MATCH OVER!** instead of GAME OVER!.
  Protocol version 11 adds the new score fields and reset opcode.

### Tests
- Rules suite now 120 checks (`commit_match_scores`, persistence across
  rematches, `reset_all_scores`).
- `test_results_scroll` (25 checks) verifies MATCH OVER!, headers, `+X`
  formatting, comma grouping and column/scrollbar clearance.
- `test_results_auto_ready` (29 checks) verifies two consecutive matches
  accumulate totals, active-match resets are ignored, non-host resets are
  rejected and host lobby reset zeroes everyone + rebroadcasts roster.
- `test_net` (55 checks) covers `total_score` wire fields and `RESET_SCORES`;
  `test_menu` (34 checks) covers the host-only button and confirmation dialog.

## [0.43.0] - 2026-12-28

### Changed
- **Reworked the 24-colour palette** (ADR-0032): replaced washed-out pale
  swatches and near-duplicate blue/purple/pink pairs with medium, saturated
  colours. All swatches now sit around L* 24–70, maintain ΔE* ≥ 26 pairwise
  separation and ≥ 38 between adjacent join-order picks, and contrast
  strongly with the light-grey droid body.
- `ThemeKit.ACCENT` now follows the revised **zenith** swatch (`#3cb8cc`).

### Tests
- `test_match_rules` tightened palette checks: min pair ΔE ≥ 24, min adjacent
  ΔE ≥ 30, L* constrained to 22–74, and base-body contrast ΔE ≥ 30.

## [0.42.0] - 2026-12-28

### Added
- **Random Head and Body styles:** both selectors now include **Random** as
  the first choice and default. Random persists as the selection and
  resolves deterministically from the player id to a concrete style, so all
  online clients render the same droid; the Style preview rolls a fresh
  seeded sample when Random is opened or selected.

### Fixed
- **Unobscured eye on every head:** moved the eye/gun assembly forward
  (`MUZZLE_LOCAL` updated to match) and trimmed the Plate/Canopy/Cake
  fronts so no crown, brim, frosting ring or shell can hide the eye lens.

### Tests
- `test_customization` expanded to 117 checks for Random defaults,
  deterministic resolution, concrete preview roll, loop over all heads,
  eye-lens clearance check and updated popup cycling.

## [0.41.1] - 2026-12-28

### Changed
- **Droid-inspired customisation redesign:** rebuilt head silhouettes with
  smooth superellipsoid/frustum meshes, layered trim, sensor pucks, crown
  studs, antenna beacon and cake icing/wicks. Cube evokes a GNK power droid,
  Mohawk a battle-droid crest, Plate/Canopy astromech domes, Wedge an MSE
  mouse droid, Antenna a probe droid and Crown a traditional jewel circlet.
- **Reworked liveries:** front-aligned droid-hangar checkerboard, podracer
  twin racing stripes with dark borders, three-tone block camo, bold rank
  chevrons, honeycomb droid plating and outlined paint splats.
- **Preview:** wider camera framing so tall heads are never cropped, added
  studio rim/fill lighting and a shadow-casting key light.
- **Menu modal backdrops:** all modals now draw the main menu's animated
  gradient shader as an opaque click-blocking backdrop instead of flat
  black.

### Tests
- `test_customization` expanded to 105 checks including shared gradient
  material on the modal blockers (now 117 after Random/eye checks).

## [0.41.0] - 2026-12-28

### Added
- **Birthday Cake head:** a frosted two-tier cake silhouette with five
  candles and emissive glowing flames, with matching Kamikaze paint overlay.
- **Traditional Crown redesign:** the crown is now a fitted band surrounded
  by eight crenellation teeth all the way around its circumference instead
  of three prongs on one side.

### Tests
- `test_customization` expanded to 105 checks for the 9-head roster,
  circumference crown teeth and Birthday Cake candles/flames.

## [0.40.1] - 2026-12-28

### Fixed
- **Opaque modal backgrounds:** menu modals (HOST, JOIN, SETTINGS and BOT
  STYLE) now use opaque panel backgrounds and a fully opaque click-blocking
  full-screen backdrop, so the main menu and any underlying modal are not
  visible or clickable behind them. BOT STYLE has its own backdrop layer
  above the lobby/HOST/JOIN modal and sits on top, removing the confusing
  three-layer UI stack.
- **Tests:** `test_customization` expanded to 97 checks for opaque blocker,
  opaque modal panels, the Style backdrop's ordering/blocking and the
  supersampled MSAA/FXAA preview pipeline.

### Changed
- **Crisper Bot Style preview:** the preview SubViewport now renders at a
  minimum 2× supersampled resolution (up to 4× on high-DPI windows) with
  4× MSAA and FXAA, then downscales through a linear-filtered texture
  instead of rendering at the small logical panel size.

## [0.40.0] - 2026-12-28

### Added
- **Droid head styles:** Dome (default), Cube, Mohawk, Plate, Wedge, Canopy,
  Antenna and Crown. Every silhouette keeps the shared forward eye/blaster
  aim rig; Kamikaze paint overlays adapt to the selected head.
- **Body/head liveries:** Circles (default), Checkerboard, Racing Stripes,
  Digital Camo, Chevrons, Hex Grid and Splatter, driven by shared shader
  modes that preserve colour crossfade and hit-impact effects.
- **BOT STYLE popup:** accessible from **STYLE** buttons beside the HOST and
  JOIN name inputs and in the connected lobby. Includes a draggable 3D
  preview (mouse/touch orbit, pitch clamped, reset view), `< Head >` /
  `< Body >` cycling arrows and a palette colour-preview slider that defaults
  to the player's assigned lobby colour.
- **Persistent customisation:** head and body choices save alongside the
  player name in `user://spectrum.cfg` and web localStorage.
- **Online sync:** protocol v10 carries head/body style ids in `HELLO` and
  roster rows and adds a lobby `STYLE` update message; server, mirror and
  local/remote models stay in sync.

### Tests
- New `test_customization` (90 checks): registry/defaults/cycling, every head
  silhouette and aim/muzzle alignment, Kamikaze overlays, all livery shader
  modes, hit recolour, preview drag/clamp/reset, popup controls, persistence
  and modal blocking.
- `test_net` (53 checks) adds `HELLO`/roster/`STYLE` customisation
  round-trips; `test_online_client` (12 checks) verifies initial and live
  lobby style sync across server, mirror and model.

## [0.39.0] - 2026-12-27

### Fixed
- **Results-screen bot colours:** the server no longer broadcasts STATE
  frames during the results phase after restoring next round's starting
  palette, and clients ignore late STATE frames once MATCH_OVER arrives.
  Remote bot models now keep their final match colour behind the results
  screen instead of reverting to different starting colours while the
  scoreboard shows everyone in the winner's colour.

### Changed
- **Bot firing grace period:** bots still track, aim and move from the
  opening frame, but hold fire for **5 seconds** after each match start.
  Added `GameConfig.bot_initial_fire_delay = 5.0`; `Bot.reset_for_match()`
  re-arms the delay when the server reuses bots for a rematch.

### Tests
- `test_bot_smoke` (14 checks) verifies the bot closes distance immediately,
  does not shoot during the first 5 s, and lands its first paint after the
  delay.
- `test_online` (22 checks) verifies no STATE frames follow MATCH_OVER.

## [0.38.0] - 2026-12-27

### Changed
- **No score penalty for getting painted**: `MatchRules.resolve_hit()` no
  longer subtracts points from the victim; only the shooter is rewarded
  (+10 paint points plus streak bonus) and the victim's streak resets.
  `GameConfig.points_lost_on_hit` is removed. `victim_lost` remains in the
  PAINT protocol/result payload as `0` for wire compatibility.

### Tests
- Updated `test_match_rules` to assert painted players keep their score
  (including the no-floor case and multi-paint flow) and `victim_lost == 0`.
  Rules suite now runs 114 checks.

## [0.37.0] - 2026-12-27

### Changed
- **Host/server defaults:** host setup starts on **Random** map and **0 bots**;
  dedicated servers also default to Random and 0 bots unless `--map`/`--bots`
  (or `SPECTRUM_MAP`) override them.
- **Default player name:** new installs default to the computer login name
  (`USER` / `USERNAME` / `LOGNAME`, truncated to 16 chars), falling back to
  `player`; a persisted saved name still takes precedence.
- **Regular powerup roster (all maps):** removed Double Jump and Magnetic.
  Added **Rocket Jump** and promoted Kamikaze into the regular set. Every map
  now rolls the same seven types: Cluster, Rapid, Shield, Speed, Super Jump,
  Rocket Jump, Kamikaze.
  - Rocket Jump gives 2.25× jump height plus a forward launch along the
    player's movement/facing and a rocket-pack blast.
  - Removed the old map-specific Ascent Spire pool.

### Tests
- Updated `test_menu` (32 checks) for Random/0-bot host defaults and the
  username default; `test_results_auto_ready` (23 checks) for dedicated
  server defaults; `test_vertical_powerups` (32 checks) for Rocket Jump,
  removal of Double Jump, and the complete all-map powerup pool.
- Server integration tests now explicitly select Discovery where their
  geometry/shot fixtures require a fixed map.

## [0.36.0] - 2026-12-27

### Changed
- **Powerup respawn delay is now 5 seconds** (was 30 seconds), default
  `GameConfig.powerup_respawn_delay = 5.0`, offline and server-authoritative.
  Initial pad spawn stagger remains unchanged.

### Tests
- Updated `test_powerup`, `test_match_rules` and `test_online_powerups` to
  assert the 5-second respawn timer.

## [0.35.0] - 2026-12-27

### Changed
- **Magnetic rebuilt as magnet-ball mode**: no more rotating the
  CharacterBody/capsule or redefining `up_direction`.
  - Magnetic attachment swaps the collision shape from the walking capsule
    to a sphere matching the droid's ball body.
  - The player root, physics collider and camera stay upright; only the
    visual droid model tilts around its ball centre onto the contact plane.
  - Movement is view-relative: camera look forward/right are projected onto
    the contact plane; looking straight into a face falls back to the last
    useful surface heading (floor→wall climbs up, ceiling→opposite wall goes
    down).
  - Contact is maintained by a constant magnetic contact speed (gravity is
    disabled), with sphere-ray support checks and slide-collision corner
    transitions for wall/ceiling/opposite-wall 270° traversal.
  - Jumping/detaching restores the capsule; ceiling detaches nudge down
    0.3 m so the taller capsule clears the ceiling.
  - Magnetic spark particles now track the actual sphere contact point on
    the wall/ceiling/floor, not always the feet.
  - Online human orientation stream uses the tilted visual droid rotation
    while magnetic so remote clients see the droid on the surface.

### Tests
- `test_vertical_powerups` expanded to 43 checks: sphere collider + upright
  root, contact-point sparks, visual model tilt, 270° magnet-ball traversal
  with view steering, view preservation on attach/jump, zero gravity drift,
  and unclamped look.

## [0.34.0] - 2026-12-25

### Changed
- **Bot vision and target priority**: bots now use a forward-facing
  **170-degree FOV**. Among visible different-colour players/bots they choose
  the **highest score** first; equal scores prefer a human target, then the
  less-crowded/closer target. Bots periodically re-check visible targets.
- **Active searching**: when no suitable target is visible, bots patrol nav
  points across map tiers (or sweep the arena on open maps) while rotating
  their facing 360° to search their forward FOV. Last-seen positions remain
  the first search lead when fresh.
- **No more idle holds**: a bot at follow range with clear line of sight now
  orbit-strafes around its target instead of standing still; if line of sight
  is blocked it keeps closing/re-pathing toward the target.

### Tests
- `test_bot_smarts` expanded to 16 checks: 170° FOV cone boundaries,
  highest-score preference, human tie-break, active search movement +
  facing scan, and orbit-hold instead of idling.

## [0.33.0] - 2026-12-25

### Changed
- **Magnetic wall traversal**: the contact surface now drives movement with
  gravity disabled while attached (constant magnetic contact speed instead of
  gravity). The full tangent frame rotates with the surface normal, allowing
  continuous 270° corner traversal (floor → wall → ceiling → opposite wall and
  onward) instead of stopping at the first wall/ceiling seam.
- **Independent magnetic camera view**: while magnetically attached, the
  player’s camera orientation is world-space and does not roll with the droid
  body. Mouse look is free/unclamped (the 80° camera pitch limit is removed;
  the visual droid head still uses its 80° rig limit). Detaching/jumping
  decomposes the view back onto an upright body without a view jump.
- **Countdown input lock** retained from 0.32.1.

### Tests
- `test_vertical_powerups` expanded to 41 checks: added a live 270° corridor
  test, preserved camera view across attach/roll/jump, stationary magnetic
  hold (gravity disabled), and free-look beyond 80°.

## [0.32.1] - 2026-12-25

### Fixed
- **Countdown input lock**: while the 3-2-1 paint-splat countdown is visible,
  a full-screen invisible `CountdownInputBlocker` plus an autoload `_input`
  guard consume mouse/touch presses and keyboard/joypad button presses, so no
  lobby buttons behind the overlay can be activated. Input is released as
  soon as the start reveal begins. `test_countdown_splat` expanded to 19
  checks for the blocker, mouse/key consumption, cancel cleanup and reveal
  release.

## [0.32.0] - 2026-12-25

### Changed
- **Smarter bots on stacked maps**: nav-node selection now prefers the bot’s
  current floor band and keeps its active route instead of re-pathing from
  mid-ramp. Ground bots on Ascent Spire climb all four ramps to the crown
  deck. Bot spawns are spread with maximin selection rather than taking the
  first N list entries.
- **Human-aware bot targeting**: bots now discover human clients through
  server-side `RemotePlayer` proxies (previously only other bots were valid
  targets), give human targets a scoring preference, periodically re-check
  visible targets, and apply a crowding penalty when many bots pick the same
  target. Nearby bots use separation steering.
- **Bot target awareness**: if a bot is targeted by another bot, it attacks
  back when it has line of sight or flees to a far waypoint when blocked.
- **Server-side target state + red-eye sync**: the server records each bot’s
  target id and streams it in `STATE` (protocol v9); clients set the remote
  bot’s eye red while it has a live target.

### Tests
- Added `test_bot_smarts` (9 checks: Spire ground-spawn layer resolution,
  actual ramp climb to the crown deck, human target preference, remote proxy
  targeting, attack-back/flee, and separation) and expanded
  `test_online_spire` (20 checks: server-recorded bot target + client red-eye
  and clear-eye state). `make test` covers 38 scenes.

## [0.31.0] - 2026-12-25

### Added
- **Ascent Spire map (`spire`)**: sixth ship arena with five platform heights
  at 0 / 3.2 / 6.4 / 9.6 / 12.8 m, four 4 m-wide ~27° spiral ramps, seven
  jump-only pads up a central shaft, 32 tier-aware spawns, six fixed powerup
  pads, and a five-tier bot navigation graph.
- **Vertical powerups (Ascent Spire pool only)**: Double Jump (one mid-air
  boost), Super Jump (3× jump height), Magnetic (walk up walls and ceilings
  with surface-relative gravity and outward jumps), and Kamikaze (no shooting,
  melee bump painting, paint-coat body visuals and a persistent paint trail).
  Pickups have distinct models/colours and HUD labels.
- **Jump and magnetic visuals**: small rocket blasts beneath the droid for
  double jumps and ground-launch super jumps; contact-point sparks while
  magnetically attached; full-body paint-splat coating during Kamikaze.
- **Network/sync support**: map-specific `powerup_pool`, server-authoritative
  Kamikaze bumps and firing guard, bot effect sync, remote paint/trail
  visuals, and protocol v8 streaming of full player orientation so wall and
  ceiling poses replicate online.

### Tests
- Added `test_vertical_powerups` (36 checks: jump heights, air-jump budget,
  live ramp traversal on all four spire ramps, magnetic wall/ceiling
  attach/jump/expiry, Kamikaze fire block/melee/trail, models and map pool)
  and `test_online_spire` (15 checks: spire table, pool filtering,
  orientation replication, online Kamikaze guard/melee).
- Extended `test_arena` for the five-tier spire checks and
  `test_bot_nav_maps` for the spire ramp path.

## [0.30.0] - 2026-12-24

### Changed
- **Paintball-impact countdown splats**: countdown numbers now sit on a
  compact localized paintball-hit splat just a bit larger than the digit
  (340 px canvas with a 220 px number) instead of a full-screen wash. The
  shader draws an irregular main paint blob, thick radial splash lobes,
  satellite droplets and wet-centre/rim shading like a paintball hitting
  the screen. Each countdown splat pops in at centre and slides down the
  screen during its one-second count; the final reveal still slides away
  before the arena appears. `test_countdown_splat` expanded from 12 to 16
  checks (compact splat size vs number font, per-number slide and restart).

## [0.29.0] - 2026-12-24

### Added
- **LEAVE GAME in the in-game settings overlay**: the ESC settings panel
  now includes a **LEAVE GAME** button. It closes the overlay with the
  cursor visible and routes through the existing main-menu leave flow:
  offline matches return straight to the menu; online guests disconnect and
  return to the menu; hosts with connected players get the existing
  end-session confirmation dialog (and leave/end hosting on confirm).
  `test_in_game_settings` expanded to 26 checks for the wired button and
  leave signal connection.

## [0.28.0] - 2026-12-24

### Added
- **Resolution setting (ADR-0021)**: new **Resolution** dropdown in main-menu
  and in-game settings with **Auto (Display)**, **720p (1280×720)** and
  **1080p (1920×1080)**. Auto picks the largest 16:9 window fitting the
  usable display; presets clamp to smaller displays preserving 16:9.
  Resolution applies to windowed mode (fullscreen keeps native display
  resolution); the choice persists in `GameSettings` and defaults to Auto.
  Pure `GameSettings.resolve_window_size()` helper is unit-testable.
- **In-game ESC settings overlay (ADR-0021)**: pressing **ESC** during a
  match, on results, or while spectating opens a compact settings panel
  above the HUD. **No pause** — the match keeps running while local
  movement/look/fire and HUD shortcuts are locked and the cursor is
  released. Closing with ESC or CLOSE restores the appropriate mouse mode.
  Mid-game panel includes only live-safe settings: Resolution, Window Mode,
  Fullscreen, V-Sync, Master/Music/SFX audio, Crosshair, Scoreboard HUD and
  Camera View (camera view now updates the player rig live via
  `GameSettings.changed`). Menu-only quality preset, render scale, MSAA,
  shadows, SSAO, fog, glow and Reset Defaults are excluded mid-game.
- `test_settings` expanded from 43 to 50 checks (resolution defaults/options/
  mapping/clamping/persistence/menu control); new `test_in_game_settings`
  (24 checks) covers ESC open/close, no-pause input lock, mouse mode intent,
  compact control set, live changes, results-screen behaviour and checkbox
  icons. Shared checkbox icon styling moved into `ThemeKit.style_checkbox`.

## [0.27.0] - 2026-12-24

### Added
- **Results auto-ready countdown (ADR-0020)**: after game over, online
  results show a 30-second **AUTO-READY IN N...** countdown. When it
  expires, the server returns every active player to the lobby marked
  ready, promotes waiting spectators, clears the results countdown and arms
  the normal all-ready match countdown so the next game starts
  automatically. Manual LOBBY/READY before expiry cancels the pending
  timer. `MATCH_OVER` carries `auto_ready_seconds`; `COUNTDOWN` carries a
  `results` flag for the results-screen timer (protocol **v7**). Dedicated
  servers accept `--results-auto-ready-seconds=30` (0 disables).
- **Random map option**: host setup, host lobby and guest vote map
  selectors now include **Random** at the top of the list
  (`MapRegistry.choices()` / `RANDOM_ID`). Selecting Random keeps the
  setting as `random` while the server resolves a concrete map for each
  round, avoiding the previously played map so repeated rounds (including
  auto-ready chains) load different random maps. Guests can also vote for
  Random; lobby/beacon labels show Random while selected.
- New `test_results_auto_ready` (22 checks) covers the 30 s MATCH_OVER /
  results-countdown fields, auto-ready lobby return, all-ready chain into
  the next match, manual-return cancellation, voting for Random, and
  different concrete maps on consecutive random rounds. `test_net` now 48
  checks, `test_results_scroll` 20 checks (HUD auto-ready label/countdown),
  and `test_menu` 30 checks (Random host/lobby options).

### Changed
- Lobby settings label displays the human-readable map name (including
  **Random**) rather than the raw map id.

## [0.26.2] - 2026-12-24

### Fixed
- **Results scrollbar overlap**: the game-over scoreboard scrollbar no
  longer paints over the right-hand score digits. Rows now fill the scroll
  content width and reserve a right gutter clear of the scrollbar, the
  scrollbar track/grabber use a custom dark-teal track plus bright cyan
  grabber, and the score panel has a little more right padding.
  `test_results_scroll` expanded to 17 checks (score digits clear of the
  bar, right gutter, custom track/grabber styles).

## [0.26.1] - 2026-12-24

### Fixed
- **Visible unchecked checkbox boxes everywhere**: the new lobby **Allow
  player votes** checkbox and host setup **Allow player voting in the lobby**
  checkbox now use the same custom box/check icon set as the settings screen
  (visible unchecked outline, accent checked glyph, and disabled variants),
  and spectator roster rows use the same styled boxes. All checkbox settings
  keep a clearly visible empty box when unchecked. `test_menu` expanded to
  29 checks asserting the voting checkboxes' unchecked/checked/disabled icon
  overrides and opaque unchecked box.

## [0.26.0] - 2026-12-24

### Added
- **Lobby voting (ADR-0019)**: non-host players can click **Map**, **Round**
  or **Bots** in the lobby to suggest a different value. Selecting one opens
  an inline confirmation in a non-blocking bottom-of-screen vote bar:
  - pressing **Y** confirms and starts a 30-second vote, recording the
    initiator's vote as YES; pressing **N** at confirmation creates no vote;
  - once created, all active human players — host included — can press
    **Y/N** to vote or change their vote (bots and spectators cannot vote);
  - each side needs 50% of active human players (`ceil(players * 0.5)`):
    reaching the YES threshold passes immediately, reaching the NO threshold
    fails immediately, otherwise the vote fails at the deadline;
  - only one vote can be active at a time; a second suggestion is rejected;
  - passing applies only the voted setting through the shared host-settings
    path, broadcasts the updated lobby state, and flashes the changed
    Map/Round/Bots control with a bright colour pulse;
  - late joiners receive the active vote snapshot and raise the eligible
    count; disconnects re-evaluate the threshold;
  - host setting changes, countdown start, match start, and turning voting
    off cancel an active vote.
- **Host voting toggle**: a new `voting_enabled` server setting (default ON),
  controllable from the host lobby **Allow player votes** checkbox and the
  pre-host setup checkbox, plus `--voting=1|0` for dedicated servers. When
  off, non-host suggestion controls are disabled and server vote starts are
  rejected.
- Protocol **v6** adds `VOTE_START`, `VOTE_CAST`, `VOTE_STATE` and carries
  `voting_enabled` in `LOBBY_STATE`/`HOST_SETTINGS`.
- New tests: `test_lobby_vote` (32 checks covering thresholds, vote changes,
  timeout, late join, host toggle, cancellation and target apply),
  `test_lobby_vote_ui` (28 checks covering confirmation Y/N, bottom bar,
  Y/N key voting/changing, result flash and disabled voting UI); `test_net`
  expanded to 46 checks for protocol v6 voting messages; `test_menu` 27
  checks for voting controls and host child `--voting` args.

## [0.25.0] - 2026-12-24

### Added
- **Impactful hit recolours (ADR-0018)**: a valid paint hit now animates the
  victim from their old colour to the shooter's colour over the 0.5 s lock
  window, with a bright emission flash, an expanding fresnel glow shell and
  ring, a short-lived coloured light, a radial burst of paint droplets, a
  silhouette punch and stronger camera kick. The local player also gets a
  paint-coloured full-screen splat-vignette flash that fades across the same
  window. Online clients play the same effect on remote players and bots.
- **0.5 s post-hit colour lock (ADR-0018)**: after being repainted, a player
  cannot change colour again for 0.5 s; hits during the window still splat
  the ball but grant no points, streak or recolour. The server (and the
  offline local authority) advances a deterministic rules clock so the rule
  is authoritative online and unit-testable. New `GameConfig.paint_lock_seconds`
  (default `0.5`), `PlayerState.paint_locked_until`, and protected-hit result
  flag. `test_match_rules` now 115 checks (new paint-protection test) and
  `test_player_model` 37 checks (hit-impact animation/effects).
- `docs/adr/0018-hit-colour-lock.md` records the rule and visual contract.

### Fixed
- **Main-menu splat highlight colours**: highlighted splats are now one
  vivid paint colour each (HOST cyan, JOIN gold, SETTINGS pink, QUIT green)
  rather than a full rainbow hue sweep. `test_menu` now 25 checks, asserting
  single-hue vivid highlights and four distinct button hues.

## [0.24.2] - 2026-12-24

### Changed
- **Main menu splat buttons**: HOST / JOIN / SETTINGS / QUIT are now rendered
  as painted splats with drips, droplets, painted rims and soft drop shadows
  (per-button splat textures for normal/hover/selected/pressed states)
  instead of rounded rectangles. Unselected splats are dark paint with light
  ink; highlighted splats (selected panel, hover and focus) burst into vivid
  multi-hue rainbow paint with a bright rim and dark ink, while the pressed
  state uses a darkened rainbow splat.
- `test_menu` expanded to 24 checks, including a multi-hue colour assertion
  for highlighted splat paint. Full suite green and exports rebuilt.

## [0.24.1] - 2026-12-24

### Fixed
- **Main menu selection highlight**: the menu no longer permanently marks
  HOST as the primary accent button. Whichever item is open — HOST, JOIN or
  SETTINGS — is highlighted with the accent style, unselected items use the
  dark slab with distinct hover/pressed/focus highlights, and closing a panel
  clears the selection. QUIT remains a plain slab with hover feedback.
- `test_menu` expanded to 23 checks covering selected/unselected styles,
  hover highlight, and highlight hand-off between HOST/JOIN/SETTINGS.

## [0.24.0] - 2026-12-24

### Added
- **Host LOBBY button on results**: online hosts now get a LOBBY button on
  the game-over screen. It returns the host to the lobby without marking
  them ready, so they can change map, round timer and bot count (and promote
  waiting spectators) before pressing READY to arm the next countdown. Guests
  keep READY (which returns ready); non-host lobby-only requests are coerced
  to ready. Protocol v5 adds the ready flag to RETURN.
- New `test_host_lobby_return` (10 checks); `test_results_scroll` now 14
  checks (host-only LOBBY button visibility); `test_net` 38 checks (RETURN
  ready flag). Full suite green and all exports built.

## [0.23.3] - 2026-12-24

### Added
- **Quit button** on the main menu alongside HOST / JOIN / SETTINGS; closes
  the game from the tilted button row. `test_menu` now covers the QUIT button.

## [0.23.2] - 2026-12-24

### Fixed
- **Visible empty checkbox state in Settings**: all settings checkboxes
  (Fullscreen, V-Sync, Shadows, SSAO, Fog, Glow, Show scores/info HUD) now use
  a crisp custom box icon — a clearly visible empty outline when off and an
  accent check over the box when on — instead of the near-invisible default
  unchecked glyph on the dark panel.
- `test_settings` expanded to 43 checks verifying custom icons, visible empty
  outlines and check stroke rendering.

## [0.23.1] - 2026-12-24

### Added
- **Fullscreen mode in Settings**: a dedicated Fullscreen toggle row plus
  clearer Window Mode options (`Windowed`, `Fullscreen`, `Exclusive
  Fullscreen`). The regular Fullscreen mode uses Godot's reliable
  `WINDOW_MODE_FULLSCREEN` path (works on Linux/Windows); Exclusive
  Fullscreen is separate. Returning to Windowed restores the previous window
  size/position. Toggle and Window Mode option stay in sync and persist.
- `test_settings` expanded to 40 checks covering Fullscreen toggling/sync.

## [0.23.0] - 2026-12-24

Host / Join / Settings menu, persistent settings screen and spectator HUD polish.

### Added
- **GameSettings autoload**: persisted `[settings]` in `user://spectrum.cfg`
  (headless tests skip persistence), live audio buses (Music / SFX),
  viewport/display application and change signals.
- **Settings screen** from the main menu:
  - Display/quality: window mode, VSync, Low/Medium/High/Ultra preset,
    render scale slider, MSAA, Shadows, SSAO, Volumetric Fog, Glow (map
    lighting/environment respects these flags; viewport updates live).
  - Audio: Master, Music/Ambient, SFX/UI volume sliders.
  - Gameplay: default crosshair (T drop / plus / dot / none), Scores/Info HUD
    toggle (default ON), camera view (First / Third person), Reset Defaults.
- **Hotkey sync**: in-game **V** (camera), **X** (crosshair) and **TAB**
  (scores HUD) update and save the same settings; the settings screen also
  responds to V/X/TAB and updates its controls live.

### Changed
- **Main menu** now shows **HOST**, **JOIN**, **SETTINGS** (old SOLO/ONLINE
  buttons removed). HOST opens host setup directly with name, server name,
  address, map, round timer and bots and passes `--bots=N` to the local
  server; JOIN opens the LAN browser/lobby. Hosting with bots replaces solo.
- HUD scores/info panels now start **ON** by default and TAB hides them on
  the first press (fixed initial state mismatch that required two presses).
- **Spectator HUD**: no reticle for any crosshair style; X is ignored and no
  crosshair notice is shown.

### Tests
- New `test_settings` (35 checks); `test_menu` updated to 16 checks for
  Host/Join/Settings and host bots. Full suite green and all exports built.

## [0.22.0] - 2026-12-24

Countdown shrank to 3 s with a full-screen paint-splat reveal.

### Changed
- **3 s countdown default**: server `countdown_seconds` default lowered from
  10 to 3 (CLI `--countdown-seconds` still overrides). Initial countdown
  broadcast is no longer duplicated on the next tick.
- **Full-screen splat countdown overlay** (`SplatOverlay` autoload, layer
  200): each countdown number (3, 2, 1) fills the screen with a large
  procedural paint splat in a fresh palette colour/shape, with a huge
  contrast number that pops in on each tick. The overlay sits above all UI
  and ignores mouse input.
- **Slide-down reveal**: when START arrives, the game scene loads underneath
  the splat; the number hides and the whole paint splat slides down off the
  bottom of the screen (~0.55 s, ease-in), revealing the match. Cancelling
  or disconnecting clears the overlay.

### Tests
- New `test_countdown_splat` (12 checks) covering overlay visibility,
  per-number colour/shape changes, input pass-through, cancel and slide-down
  completion; `test_lobby_auto_start` now 15 checks incl. default 3 s
  countdown. Full suite green and all exports built.

## [0.21.1] - 2026-12-24

### Fixed
- **Host + bots start**: lobby bots now count as ready participants when
  deciding whether a lobby can start. Ready human count + live lobby bots
  must be at least 2, so a ready host with a bot automatically arms the
  countdown and a host force-start succeeds with a bot while unready guests
  become spectators. Auto-countdown and countdown-expiry checks also require
  at least one connected human (bots alone never start a match).
- Added `test_host_bot_start` (13 checks) covering auto countdown with
  host+bot and host force-start with host+bot+unready guest. Full suite green
  and all exports built.

## [0.21.0] - 2026-12-24

Lobby flow: automatic countdown when everyone is ready, host-only force start.

### Changed
- **All-ready auto countdown**: when every active lobby player is READY (at
  least 2 players) the server automatically arms the countdown; no normal
  Start Match click is required. Readiness still locks once the countdown is
  running, late joiners during a countdown remain forced ready, and
  countdown expiry with fewer than 2 ready players cancels cleanly.
- **Host/server Start Match**: the START MATCH button is now visible only to
  the host/server and enabled when a forced start is possible. Pressing it
  auto-readies the host, starts the countdown with all ready players, and
  demotes every other unready active player to spectator for that match
  (they are bounced out of a previous results screen if needed, enter the
  game as spectators, and are promoted again next lobby). Non-host start
  requests are ignored.
- Demoted lobby spectators show `SPECTATING` with READY disabled in the
  menu; host settings remain host-only.
- Added `--countdown-seconds=N` dedicated-server CLI flag (default 10;
  also used by hosted-server integration tests).
- New `test_lobby_auto_start` (14 checks); updated `test_lobby_lock`,
  `test_online`, `test_host_lan`, `test_online_client`,
  `test_online_powerups`, `test_explosion` and `test_scale` for automatic
  countdowns. Full suite green and all exports built.

## [0.20.1] - 2026-12-24

### Fixed
- **Game-over score scrolling**: the results screen now uses a fixed column
  (title, winner, chart, action buttons) with a dedicated scrollable player
  score panel and a visible styled scrollbar. Up to 24 standings rows scroll
  inside the panel (mouse wheel / drag / keyboard) without pushing the chart
  or READY/PLAY AGAIN/MAIN MENU buttons off screen. Live score/colour HUD
  panels and transient notifications hide under the results overlay.
- Added `test_results_scroll` (12 checks) covering overflow, scrolling to the
  last row, fixed buttons/chart positions, short-list reset and HUD hiding.
  Full suite green and all exports built.

## [0.20.0] - 2026-12-24

Three new structured ship levels plus bot waypoint navigation.

### Added
- **Habitat Deck (`habitat`)**: 15 function-specific 8×8 m rooms joined by
  3 m corridors and a 3 m perimeter loop. Rooms are furnished for their role:
  3 crew quarters (bunks/lockers), galley/mess (counters/tables/seating),
  medical bay (beds/console), Command Bridge, Science Lab, Comms/Ops and
  Workshop, briefing room, recreation lounge, hydroponics planters, two
  storage rooms and an armory. New paintable props: `bunk`, `bed`, `counter`
  and `planter`; room metadata returned for tests/navigation.
- **Cargo Hold (`cargo`)**: dense 7×5 crate-stack warehouse (30 stacks, 5
  open loading bays) with exactly 3 m aisles in both axes, paintable crates,
  pods, lockers, lamps and a visual overhead gantry.
- **Gantry Decks (`decks`)**: three levels at 0 / 3.2 / 6.4 m with a
  mezzanine ring around a central atrium, an upper bridge and four 3 m ramps
  (~27°) linking lower↔mezzanine↔upper; new elevated floor slab/railing
  helpers, under-deck lighting and level-aware spawns/powerup pads.
- **Bot waypoint navigation**: structured maps return `nav_nodes`/`nav_edges`
  (auto visibility graph for habitat/cargo, explicit level/ramp edges for
  decks). Bots route around walls and across ramps via `Bot.set_nav_graph()`
  when direct steering is blocked; open-octagon maps keep the original AI.
- Map metadata (rooms/corridors/aisles/levels/ramp specs/nav graph) and new
  ADR-0017.

### Tests
- `test_arena` expanded to 91 checks (room functions/furnishings, 3 m
  corridors and aisles, multi-level decks, pad clearance, nav graphs);
  new `test_bot_nav_maps` (7 checks) verifies pathing and bot movement on all
  three maps. Full suite green and all exports built.

## [0.19.0] - 2026-12-24

Uniform powerups, unique pickup models, and online powerup support.

### Changed
- **Powerup roster (ADR-0016)**: removed tiers and Burst Fire. Four uniform
  10 s effects: **Cluster Fire** (3-ball spread, replaces Scatter),
  **Rapid Fire** (fixed 20-ball burst, 0.5 s cadence, 10 s exhausted),
  **Shield** (ricochet) and new **Speed Boost** (+35% movement speed).
- **Fixed map pads, random spawns, 30 s respawn**: every market point in
  `map_info.powerup_points` is a permanent pad; each spawn/respawn rolls a
  uniform random type; collected pads return after 30 s.
- **Unique pickup models + 3 s white pulse**: Cluster = 3-sphere triangle,
  Rapid = 3-sphere line, Shield = translucent torus, Speed = stacked
  chevrons. All are the same scale, hover/rotate, and pulse smoothly toward
  white on a 3.0 s period with a dark halo-friendly glow.
- **Online powerups**: server owns pad state, timers, random rolls, active
  effects, Cluster/Rapid fire validation and Shield ricochets on server-side
  proxies; bots participate in pickup detection/effects. Protocol v4 adds
  `POWERUPS` snapshots (pads + active effects); clients build display-only
  mirrors at the fixed pads, mirror local HUD/fire effects, and cache the
  latest snapshot across the START scene transition. Speed Boost applies via
  the shared movement multiplier for players and bots.

### Tests
- `test_powerup` expanded to 44 checks (uniform 10 s, 30 s respawn, unique
  models, 3 s white pulse, speed boost, cluster/rapid/shield, expiry);
  `test_net` covers `POWERUPS`; new `test_online_powerups` (27 checks)
  covers server/client mirroring, pickup collection, respawn, expiry,
  authoritative cluster/rapid fire and shield ricochet. Full suite green and
  all exports built.

## [0.18.0] - 2026-12-24

Selectable crosshairs plus jump/bounce and airborne rolling tuning.

### Added
- **Crosshair selection (X)**: cycle between a refined ballistic-drop "T"
  reticle, a classic plus, a single dot and no crosshair at all. The choice is
  remembered across rematches and a brief `CROSSHAIR: …` notice appears on
  change; the HUD click hint mentions X. Reticles are drawn with anti-aliased
  strokes and a dark halo for readability, tinted with the local player's
  readable colour.

### Changed
- **Jump height trimmed**: `jump_velocity` 5.5 → 5.0 (apex ~1.5 m → ~1.3 m)
  for a slightly weightier jump.
- **More landing bounce**: camera dip/rebound increased to roughly 7 cm / 2 cm
  and droid squash/rebound to roughly 8% / 2%, still scaled by fall speed.
- **Airborne rolling**: the BB-8 body keeps rolling/spinning with horizontal
  momentum while airborne instead of freezing on takeoff.

### Tests
- `test_hud_notifications` expanded to 22 checks with X binding, all four
  crosshair modes, toast notice and fade; `test_movement_feel` expanded to
  16 checks with jump apex, stronger bounce and airborne roll checks. Full
  suite green and all exports built.

## [0.17.0] - 2026-12-24

Movement feel pass: momentum, landing bounce and cleaner paintballs.

### Changed
- **Paintball trails removed**: dropped the CPUParticles trail from
  paintballs; the sphere mesh, collision, impact splat/burst and sounds remain.
- **Movement momentum (players and bots)**: ground acceleration lowered from
  24 to 17 m/s² and deceleration from 20 to 11 m/s², giving a ~0.35 s ramp to
  full speed and a short (~1.7 m) glide on release while keeping input turns
  responsive. Bots share the same movement flow.
- **Third-person acceleration lag**: the shoulder camera trails subtly
  (up to 6 cm) opposite horizontal acceleration for extra weight.
- **Landing bounce**: camera landing dip is now an underdamped spring (dips,
  rebounds slightly and settles); the droid model squashes and rebounds in
  sync, scaled by fall speed. Tiny step-downs still do not trigger it.

### Tests
- New `test_movement_feel` (14 checks) covering acceleration/deceleration
  momentum, camera bounce, droid squash/rebound and no-trail paintballs;
  `test_interpolation` updated to assert no trail on client balls. Full suite
  green and all exports built.

## [0.16.1] - 2026-12-24

### Fixed
- Streak notifications on the HUD are now transient: each streak increment
  flashes `STREAK ×N` (and any streak bonus) for a short window and then
  clears instead of remaining permanently on screen; losing the streak or
  showing results hides it immediately.
- Third-person head aim eases toward the crosshair target instead of
  snapping when the aim ray jumps between near and far surfaces. First-person
  and bot/remote aim remain immediate.
- Added `test_hud_notifications` (12 checks); `test_third_person` expanded to
  20 checks with head smoothing coverage. README refreshed to current state
  and `docs/ONLINE.md` updated to 60 Hz input cadence.

## [0.16.0] - 2026-12-24

60 Hz networking, remote interpolation, bot-roster reconciliation and
over-the-shoulder third-person aiming.

### Changed
- **60 Hz network cadence aligned to physics ticks**: server broadcasts one
  shared binary STATE frame per physics tick (built/packed once, fanned out
  to all clients); clients stream INPUT once per physics tick. Replaced the
  old 20 Hz timers.
- **Remote snapshot interpolation** (`RemoteInterpolator`): timestamped
  buffers (50 ms render delay, capped 70 ms extrapolation, teleport snap,
  shortest-arc yaw) for remote players and bots; droid rolling/head aim now
  update at render rate so bodies roll smoothly between snapshots.
- **Server-authoritative paintballs** skip all cosmetic work (mesh/trail/
  splat projection/persistent SplatField/particle bursts/sounds); bots are
  frozen and in-flight balls cleared while results/lobby are shown.
- **Bot roster reconciliation**: host bot-count changes in the lobby add/remove
  bots and broadcast ROSTER immediately (old bots removed from group/rules/
  colours; stable IDs when count unchanged); humans displace bots when the
  room is full; bots refill when a human leaves; boot `--bots=N` now spawns
  lobby bots too.
- **Over-the-shoulder third-person camera**: right shoulder (+0.62 m),
  behind (~3.0 m), above the droid (~1.95 m), world-only spring-arm collision,
  compressed-arm droid hiding, 84° third-person FOV; V toggles first person
  (eye camera, model hidden) and third person.
- **Crosshair/head/gun convergence**: the active camera's centre ray is the
  canonical aim target (own RID excluded); head pivot yaws/pitches around the
  body centre to point eye + gun at that target; muzzle aims to the same
  target in both first and third person.
- **Protocol v3**: INPUT carries the aim target; server computes head aim and
  authoritative muzzle/direction from it (falls back to yaw/pitch when zero);
  STATE carries head aim yaw/pitch for humans (and bot pitch for bots).
- HUD click hint mentions V toggles the camera view.
- **App icon + menu backdrop**: square S icon resized to 16/24/32/48/64/
  128/256/512 PNGs plus multi-size Windows ICO; set as project icon and
  Windows export icon (Web icons regenerate from it). Main menu title now
  uses the transparent PNG over an animated colour-shifting paint-ribbon
  shader background.

### Tests
- New `test_interpolation` (10 checks) and `test_third_person` (15 checks);
  `test_host_lan` extended to 23 checks with immediate lobby bot-count
  reconciliation; `test_player_model` at 32 checks; all suites green.
## [0.15.0] - 2026-12-24

Player/bot model overhaul: BB-8-style rolling sphere + sliding domed head.

### Changed
- Replaced the pill/eye-stalk/gun-stalk model with a shared BB-8 droid rig:
  - 1 m diameter rolling body sphere; world-space rolling from actual
    displacement / radius (no sliding, independent of aim yaw).
  - 0.3 m domed head pivoting around the body centre ±80°, sliding over
    the sphere as you look up/down/left/right.
  - Eye fixed 0.1 m below head top, paintball gun fixed 0.2 m below top,
    vertically aligned on the dome front; muzzle always outside body.
  - Object-space bold procedural pattern: light grey base, player-colour
    equatorial belt, four big body discs, alternating head segments and
    cap, accent gun band; no textures/UV seams.
  - Eye target tell preserved; recoil/hit pulse adapted to head/gun.
- Cameras: eye height 1.2 m, pitch limit ±80°, default first-person; V
  toggles third person; own model hidden in first person only.
- Aiming/firing: crosshair ray excludes own collider RID; server spawns
  authoritative balls from the shared droid muzzle helper; player and
  remote collider capsules widened to match the 1 m body (0.5 m radius).
- Bots and remote players use the shared model (remote head pitch from
  STATE, body roll from position deltas). Bot LOS/chest heights retuned.
- New `test_player_model` (31 checks) covering dimensions, pivot, tilt,
  muzzle clearance, self-shot clearance, rolling math, accents and V toggle.
## [0.14.0] - 2026-12-24

Visual/animation polish for the forward-plus desktop vertical slice.

### Added
- **Procedural character animation**: player/bot models bob while moving,
  lean into strafes, squash on hit, and kick/recover their gun stalk on
  fire. First-person camera gets a subtle movement bob.
- **Projectile VFX**: cache shared paintball materials, emissive glossy
  paintballs, and a CPU-particle paint trail behind each projectile.
- **Pickup burst**: powerup collection fires a coloured paint droplet burst.
- **Forward+ atmosphere**: ACES tonemapping, SSAO, soft-light glow, HDR
  glow threshold, volumetric fog + depth fog, contrast/saturation grade,
  shadow-casting sun, emissive wall guide strips in both ship maps.

## [0.13.0] - 2026-12-24

Game-feel pass: movement, camera, shot feedback, particles and starter audio.

### Added
- **Starter SFX bank** (`assets/audio/*.wav`, generated by `tools/gen_audio.py`):
  fire, splat, hitmarker, jump, land, hurt, pickup, round start, UI click,
  looping ship ambient bed. `Sound` autoload pools 2D SFX and positional 3D
  sounds; headless/server runs skip playback.
- **Movement feel**: coyote time (0.12 s), jump buffering (0.12 s), softer
  ground deceleration, landing detection with speed-scaled camera dip and
  landing/jump sounds.
- **Camera juice**: base 88° FOV, fire FOV kick + tiny recoil shake, speed
  FOV bias, damage shake, third/first-person safe camera offsets.
- **Shot feedback**: muzzle flash + brief muzzle light on every player/bot
  shot, persistent paint splats plus one-shot paint droplet bursts, HUD
  crosshair hitmarker + hit tick sound, red damage flash on being painted.
- Ambient bed starts with the match and stops on scene exit; round-start
  horn on match load.

## [0.12.0] - 2026-12-23

LAN party hosting release: desktop clients host, LAN clients discover,
dedicated server remains optional.

### Added
- **Client hosting**: ONLINE → HOST GAME spawns a headless server child
  process using the same executable, passes a host token, runs local
  server + client on one PC, and joins via localhost. Host-only lobby
  controls (map, round timer, online bot fill).
- **LAN discovery + browser**: UDP discovery on port **8002** (server
  beacon + client browser) with auto-refresh, server name/map/player
  info, click-to-join, manual favourites (★) and automatic recent-server
  history persisted in `user://spectrum.cfg`. Direct address still works.
- **Host port defaults**: WebSocket/TCP **8001**, auto-tries 8001–8010
  on bind conflicts, discovery replies advertise the actual port.
- **Round timer**: default **10 minutes**, host-configurable
  (2/5/10/15/unlimited). Round ends on single colour or timer; winner by
  points/streak/join order. HUD timer; offline solo also uses 10 min.
- **Spectators**: mid-match joiners watch the current round, are promoted
  to active players when the lobby reopens, and get a LEAVE button.
- **Map switching between rounds** without restarting the server.
- Host exit confirmation when other players are connected; graceful
  `SHUT_DOWN` broadcast + hosted server self-termination (parent PID watch).
- Windows export preset and `make windows`; project default renderer
  switched to **Forward+** for desktop (web override stays Compatibility).

### Fixed
- Server map selection uses the selected map at match start; final
  standings colours still snapshot before next-round resets.
- `OS.is_process_running` parent watcher replaced with Unix/Windows
  parent-liveness checks.

### Tests
- New `test_host_lan` integration test: process spawn, host token, UDP
  discovery, host settings broadcast/rejection, map switch, timer expiry,
  spectator promotion, host shutdown/farewell.

## [0.11.0] - 2026-12-23

The 2001 overhaul: octagonal ship maps, persistent cone-cast splats, a
compact binary protocol and a hardened online lobby.

### Added / Rewritten
- **Two 2001-inspired octagonal ship maps** via `MapRegistry` / `ArenaMap`:
  - **Discovery Deck** — white-paneled centrifuge atrium, central 1:4:9
    monolith, hologram pedestal, four raised galleries with ramps, HAL-red
    sensor eyes, framed procedural art, Jupiter/starfield vista.
  - **EVA Pod Bay** — darker octagonal hangar with four pod bays, north and
    south gantry catwalks, freight lanes and a Jupiter view.
  - Static geometry is batched into a few material meshes with one merged
    concave collider; props are merged per-prop visuals/collision.
  - Offline map selector in the SOLO popup; online server map id rides
    WELCOME/START (selectable with `SPECTRUM_MAP` on the server).
- **Splat engine overhaul** (`scripts/world/splat.gd`):
  - impact spray inside a ~170° cone from ~1–3 cm off the surface, with
    ray-projected dabs that wrap onto adjacent faces/corners/vertices;
  - repeat hits merge and grow the same cluster;
  - gravity drips down vertical surfaces, puddles on floors, directional
    streaks and satellite droplets on grazing hits;
  - persistent until scene/match teardown, baked into per-cell ArrayMeshes
    with one shared shader (no per-splat nodes, no per-colour materials).
- **Compact binary protocol** (`scripts/net/protocol.gd`): version + opcode
  envelope over WebSocket binary frames; no JSON wire path or fallback.
  Palette indices instead of RGB floats; UTF-8 names; typed
  encode/decode with malformed/truncated/version rejection.
- **WebSocket hardening**: header validation, bounded handshake/frame/
  fragment buffers, continuation-frame reassembly, masked-frame
  enforcement, write-queue backpressure and single-encode broadcasts.
- New lobby-lock suite (`test_lobby_lock`) and binary/fragmentation tests.

### Changed / Fixed
- **Countdown lock**: start requires >=2 players and everyone ready; once
  armed, unready is refused, late joiners are forced ready and inherit the
  countdown, departures do not cancel it; expiry with <2 remaining cancels
  instead of starting a solo match.
- **No pause**: removed pause input/overlay/process-mode so simulation
  never continues behind a PAUSED screen.
- **Online results** now show authoritative server standings; local state
  is matched by id so "YOU WIN!" and the local-row highlight work.
- **Main menu from results** disconnects the socket (READY still returns
  to the lobby keeping the connection).
- **Online mirror scores/streaks** now follow full authoritative PAINT
  data (victim penalty, streak resets, total paints); rematches reset
  score/streak/total_paints at match start.
- **Player ids are monotonic** — leaving and joining never reuses an id
  (fixes mirror/roster/spawn/paint misaddressing).
- **Bots no longer spawn on the human's spawn point**; bot force/up-force
  config values are now actually applied to bot shots.
- **Connection failure** no longer fires spuriously after a normal
  disconnect; host address edits propagate to the JOIN field and JOIN
  normalizes missing `ws://`.
- **HUD**: scoreboard/colour pie rebuild only when their content changes.
  Lobby checkbox icons are cached; max bots capped at 23 (24 players).
- **Paintballs** reuse their overlap probe shape/query every tick.

### Tests
- Updated all suites for the new maps/protocol/splats; added binary,
  fragmentation, oversized-frame, lobby-lock, ID-reuse, rematch-reset,
  authoritative mirror, splat-growth and local-winner result checks.

## [0.10.2] - 2026-12-23

"Shooting the ground still doesn't work" — diagnosed as legibility, not
mechanics: an integration repro (real game scene, real launch physics,
shallow tangential rim-lane shots) proves floor splats spawn at correct
positions with up-normals. What the author saw was paint that exists but
cannot be read: dark floors + lowered ambient + near-black palette
entries, plus pool pressure evicting floor marks fast in busy fights.

### Changed
- Floors lightened to a sterile light deck (albedo 0.34 -> 0.52) —
  splat contrast returns and the reference aesthetic improves.
- Splats carry faint self-illumination (energy 0.22): readable on any
  surface and in unlit corners; below Forward+ bloom thresholds, so the
  mood is untouched.
- Splat pool 150 -> 220: fresh floor marks survive longer firefight
  churn instead of being evicted within seconds.

### Tests
- New test_floor_splats integration suite pins the whole path offline:
  six shallow probes across three azimuths must yield >= 4 up-normal
  floor splats, every probe resolved. All suites green.

## [0.10.1] - 2026-12-23

Room-scale layout pass: purposeful spaces instead of stuff along walls.

### Changed
- **Rooms with purpose** (author direction): furnishing rebuilt around
  ROOMS — eighteen storage-dense stretches (cabinetry at radius-aware
  cadence so wide units never intersect on small rings), each with a
  FOCAL centrepiece in the lane in front (table clusters, desks, crate
  anchors, benches); the gaps between rooms plus the arc openings read
  as passageways. Companion chairs thinned and placement-validated.
- **Gallery relocated to passage walls**: dense cabinetry physically
  blankets the rings, so framed art now hangs on the radial stub faces
  flanking every junction (18 frames) — corridors carry the pictures,
  rooms carry the storage. Motif/portrait cycling unchanged.
- Sconces and mounts validate against occupied furniture silhouettes
  (no more sconce globe inside a bookcase).

### Fixed
- **Ramps record footprints** — they recorded nothing, so spawn, lamp
  and scatter validators walked straight into slopes and perched props
  on them (author screenshot). Conservative boxes now keep everything
  off the wedges; prop-vs-ramp intersections stay auditable.
- Cadence is radius-aware (a 1.8 m counter needs ~12 deg at r12, not
  the flat 7 deg that caused the colliding-object screenshots).

### Tests
- Overlap audit clean across 285 footprints; test_props gallery/light
  contracts re-based for stub-mounted art (13 checks); all 17 suites
  green incl. scale N=2/26.

## [0.10.0] - 2026-12-23

Gallery-lit furnished station: real lights, framed art, open passages.

### Added
- **Lighting system**: the holo pedestal is now the shadow-casting hero
  light; wall sconces and floor lamps carry cheap point lights across
  the rings and lanes (~20 fixtures). Painted fixtures recast their new
  colour — `take_paint` retints globes AND photons. Ambient steps down
  so the fixtures read as actual illumination.
- **Framed wall art (13 frames)**: procedurally drawn motifs cycling by
  index — constellations, solar systems, robot blueprints, circuit
  traces, orbit diagrams — seeded per frame (identical every build),
  muted cold palettes, landscape/portrait alternation, mounted between
  furnishing slots on validated wall coverage.
- **Open passages**: `ARC_OPENINGS` cuts full-height windows through
  eleven interior arc segments (staggered per ring) — extra routes,
  fewer blank walls; mounting/furnishing logic treats them as bare wall.
- Base conduits ("skirts") run each ring's free face in panel-length
  runs; vent plates greeble the floors; lane scatter plants multi-piece
  clusters (table sets, crate stacks, tank pairs, stool+chair pairs)
  in the big voids. Prop count: 151 -> 252.

### Changed
- **Furniture never straddles a wall edge**: mount validation now checks
  coverage across each unit's FULL width (width-derived angular pad);
  cadence densified 16-20 deg -> 12-14 deg.
- Portholes stay EXTERIOR-only (rim); interior walls carry the openings
  instead. Crates anchor beside structures (lone clusters read as
  debris). Console rebuilt: solid cabinet, recessed bezel screen on a
  wedge, key row — the old tilted slab read as a glitching display.

### Fixed
- Power-up spawners tick on PHYSICS again — spawning no longer depends
  on render rate (a heavily furnished headless world used to lag render
  ticks behind physics and pop pickups "late"; deterministic suites
  caught it, and it was always conceptually wrong).

### Tests
- test_arena: watertight bands still proven after multi-span refactor;
  openings respected by mounting (20 checks). test_props grows gallery/
  lighting contracts: varied textures, every fixture lit, exactly one
  shadow caster, painted-sconce recolour (13 checks). Overlap audit:
  zero violations across 258 footprints. All 17 suites green incl.
  scale N=2/26.

## [0.9.1] - 2026-12-22

Ghost walls fixed and the arena furnished like a lived-in station.

### Fixed
- **Ghost walls / one-dimensional columns** (author screenshots): the
  v0.9.0 arc bands swept only their outer skin and top cap — the inner
  face simply did not exist, so walls rasterized away from the far side
  (collision still blocked you: solid to the feet, invisible to the
  eye), and end caps double-covered. `_arc_band_faces` now sweeps all
  four skins plus exact two-triangle caps; structural materials render
  double-sided regardless (winding regressions can never hide a wall
  again). New headless guard: every undirected edge of a generated band
  must appear exactly twice — watertightness proven without a renderer.

### Changed
- **HEAPS more furniture (151 props, was 38)**: every maze ring now
  carries flush wall units — shelves, desks, bookcases, counters — via
  a deterministic furnishing pass that plants only where an arc (or a
  window slit) actually backs the spot, dodging stub junctions,
  bunkers, authored galleys/decks/hub kit. Companion chairs land in the
  lanes. Two full galleys (rim kitchen run backed on the 180-230 arc;
  deck-2 galley) with counter runs, wall cabinets, fridges, table and
  seating. Kinds: shelf, desk, bookcase, counter, cabinet, fridge,
  locker, tank, crate, stool added alongside the landmarks.
- **Every piece tints ALONE** (author: hitting one chair must not
  repaint the table): composites dissolved into independent Prop nodes
  with per-piece materials; test_props pins the independence contract.
- Overlap audit upgraded to exact OBB separation (SAT); wall-vs-wall
  junction pairs exempt by design. Zero deep intersections asserted at
  build time (`info.overlaps`).

### Tests
- test_arena: watertight-band proof, double-sided material pins,
  overlap audit == 0, power-up survival (19 checks).
- test_props: kit size, unique ids, grey-at-spawn, neighbour
  independence, projectile repaint + recolour, zero scoring (8 checks).
- All 17 suites green incl. scale phases N=2/8/26.

## [0.9.0] - 2026-12-22

The cinematic workover: maze refined, sky enclosed, station furnished,
interface unified, palette rebuilt — verified at every roster size.

### Changed
- **Smooth arc walls**: `ringarc` pieces are now true curved bands — one
  generated ribbon mesh feeding both the renderer and a concave trimesh
  collider (~4 deg sampling). The overlapping chord boxes that read
  clunky are gone; splat decals get exact curved-surface normals.
- **Hangar canopy**: the star dome is enclosed by a structural roof —
  twelve radial girders, three staggered concentric ring girders and an
  oculus collar (cold emissive strip) over the hub. Stars stay visible
  between members; high lobs splat on girder undersides. A dim planet
  hangs low beyond the rim as the establishing-shot anchor.
- **2001 prop kit (38 props)**: monolith landmarks, table+chair
  clusters, consoles with emissive screens, tank pairs with pipe runs,
  airlock hatch rings, benches, locker banks, crate stacks, portholes
  set into the rings, conduit bands hugging four walls, and a glowing
  holo pedestal under the oculus. All bland greys until struck: any
  paintball hit tints the whole object (primary hue + darkened
  secondary), last hit wins, no score attached. Online, hits route
  through the server (`prop_hit` -> authoritative `prop_paint` echo with
  the shooter's colour; state rides START). Floor gained panel-line
  detailing; fog + subtle bloom joined the atmosphere (desktop exports
  render Forward+ so glow works; web keeps Compatibility, degrading
  gracefully).
- **Curated palette (ADR-0015 supersedes ADR-0008)**: the golden-angle
  rainbow is replaced by 24 swatches picked from the author's candidate
  set via max-min CIELAB distance (min pairwise dE 20.6) and ordered so
  join-order neighbours contrast maximally (min adjacent 23.6). Names
  restyled to the station mood (dusk, apollo, lagoon ... regolith,
  lunar). Roster caps at 24 — joins past it bounce cleanly.
- **UI themed as one system** (ThemeKit): zenith-cyan accent, cool
  near-black panels/backdrop, SOLO slab kept plain. Player colours used
  as text/chips pass a luminance-aware legibility filter (dark swatches
  lighten for rendering only — paints stay pure); filled scoreboard/
  lobby bands pick dark-or-light ink by band luminance.
- **Network robustness found by scale testing**: servers now flush a
  client's farewell frames before tearing the socket down (bounced
  players actually receive SHUT_DOWN), and clients drain packets before
  state checks so the rejection reason beats the close frame.

### Added
- Suites: test_props (kit builds grey, whole-object repaint on hit,
  recolour-on-second-hit, zero scoring), test_scale (N=2/8/26 simulated
  clients: cap enforcement + bounces, unique fair spawns, state fan-out,
  prop-tint relay to every mirror), plus probe_ui screenshots harness.
- test_match_rules now pins the palette contract in perceptual space
  (Lab dE floors + adjacency ordering) instead of hue-wheel math.

## [0.8.3] - 2026-12-22

### Changed
- **Circular-maze arena** (author references): the interior is rebuilt
  around concentric ARC rings — five staggered arc walls at r12/20/28/36/44
  plus a heavier rim ring at r50, each ring's gaps rotated from its
  neighbours' so paths spiral instead of running clean across the bowl.
  Arcs are chord-box chains hugging the circle (the outer ring's
  technique, new `ringarc` cover kind). Nine radial stubs sit at arc
  ENDPOINTS forming T-junctions and detour-forcing pockets; two rim
  windows keep shoot-through slits; half-bunkers moved into the open
  lanes. Full-height count 16 -> 30 pieces.
- **Spawns in the lanes**: bands resited between the rings
  (r47/32/24/16, 8 per band); spawn nudging gained a radius jitter so
  candidates duck footprint edges without crossing ring walls. All 32
  spawns re-validated. Power-up points moved onto lane centres.

### Fixed
- **Splat on every surface**: floor hits (and deck/hub/ramp undersides)
  could die silently — the contact-splat fan only probed forward/up, so
  shallow grazes found no surface and were skipped by design. When the
  fan finds nothing, the ball now probes ALL directions within the same
  0.6 m budget: genuine contact surfaces ground immediately while
  mid-air edge-passes stay unpainted (the anti-floating-splat guarantee
  is unchanged). New test_splat_surfaces suite pins steep/shallow floor
  lobs and platform-underside hits (box AND cylinder floors).

### Tests
- test_arena re-pinned for the maze kinds (arc rings >= 15, stubs >= 6,
  windows >= 2, halves 4-6); all 32 spawns clear the denser geometry.
- test_online_client firing check made deterministic (hub +Z corridor):
  random lane spawns used to have cosmetic balls eaten by ring walls
  before the check frame.

## [0.8.1] - 2026-12-22

Live-match feedback on the arena: six fixes in one pass.

### Changed
- **Arena tightened and densified**: playfield radius 70 → 55 m — chords
  stop being sniper lanes; cover table re-spaced so density per area
  stays close to before. Spawn bands rescaled (48/34/20); all 32 spawns
  re-validated against the new geometry.
- **Cover rebalanced**: full-height walls now dominate (12 spokes +
  4 windowed walls); half-height firing bunkers reduced to 5 scattered
  obstacles instead of co-stars.
- **Muzzle velocity 30 → 22 m/s** (lifetime unchanged): max ball range
  scales as v²/g, so full-map lanes die while mid-range duels stay
  natural. Bot ballistic aim reads the config value, so bots compensate
  automatically.

### Fixed
- **Gun raised toward eye height**: mount moved from shoulder-low to
  within ~0.15 m of the eye axis. Window shots used to clip the sill at
  near window planes because convergence cancels the muzzle offset only
  at the far hit point; the smaller offset clears the opening at any
  distance.
- **Paintballs explode on player contact, same colour included**: the
  HitArea cannot see layer-0 remote proxies, so a sphere probe catches
  them each tick. Any player overlap splats at the victim's side facing
  the ball and kills it; rules still resolve only valid (different-
  colour) hits; shield ricochet is untouched (designed immunity).
- **Info HUD starts hidden**: score panel, colour pie and version label
  are off at match start; TAB toggles them (results/pause overlays are
  functional screens and unaffected).

### Tests
- New test_explosion suite (same-colour duel: ball dies, no paint
  event, no score change; message-driven around real-ms countdown).
- Smoke parallax assertion replaced by the eye-axis pin (lateral/
  vertical <= 0.16 m) — the deliberate small parallax made "launch is
  not parallel" obsolete; crosshair convergence check kept.

## [0.8.0] - 2026-12-22

### Added
- **Circular arena map** (`ArenaMap`, ship deck retired): ~140 m sealed
  bowl — solid outer wall of overlapping chord boxes (no gates, nobody
  falls off), domed starfield sky (procedural texture on an inverted
  sphere), radial cover spokes, waist-high firing walls, windowed walls
  (sill/header/posts leave a shoot-through opening), central hub and two
  raised decks reached by gentle <=30 deg ramps — walking on/off them
  never needs a jump.
- **Fair 32-player spawns**: the arena defines 32 unique spawn points in
  three bands; the server assigns player one randomly and every later
  player the spot furthest from all already-placed players (maximin,
  random tie-break) via `SpawnPicker`. Assignments ride in ROSTER rows;
  clients place themselves and remote players from them. Each match now
  starts with a similar-but-different spread.
- New suites: test_arena (picker property, spawn placement vs built
  geometry, ramp gentleness, closed ring), plus probe_arena screenshots.

### Changed
- Tests re-based onto arena geometry (clear chords for duels, live-position
  movement sync, centre-facing fire); bot-nav encounter budget raised for
  the bigger map.

## [0.7.4] - 2026-12-22

### Added
- **TAB hides the info HUD** (score / colours pie / version) for
  immersion; reticle and gameplay feedback stay.
- **Scoreboard restyled to match the lobby list**: names in player
  colours; the local player's row is a filled colour band with dark
  text; the redundant swatch and the tofu "→" prefix are gone.
- **Server log formatting**: every line timestamped
  `YYYY-MM-DD HH:MM:SS [server] …`; match start reads
  `{n} players are painting {map}`; match over reads
  `match over: {winner} painted {map} {colour}`. Map name lives on
  ShipDeckMap.MAP_NAME.

### Fixed
- **Return-to-lobby is per player now**: match over resets everyone's
  ready flag once (and starting colours); each player's READY on the
  results screen unicasts them back to the lobby and readies only them.
  Previously one press yanked everybody back at once and the broadcast
  skipped later returns entirely, leaving some players stranded on the
  results screen.
- Duplicate `_unhandled_input` in GameHUD broke the class parse (which
  cascaded into every suite that instantiates the game scene).

## [0.7.3] - 2026-12-21

### Fixed
- **Duplicate players on the results screen**: client mirror state ids
  now pin to the server roster ids. Free-running mirror ids drifted
  after any leave/join, and roster sync then re-added the same row as a
  "new" player — duplicates piled up and corrupted mirrored standings
  and the winner (author screenshot: two "P2" rows, winner at score 0).
- **Version label honesty**: the v0.7.2 batch shipped without bumping
  config/version, so every build displayed "v0.7.1 (dev build …)" and
  looked stale even when current.

## [0.7.2] - 2026-12-21 (retroactive)

- Vote-to-start lobby flow (first press arms the countdown, repeats
  never restart it, all-press skips it); server logs "{name} wants to
  start (x/y pressed)".
- Authoritative MATCH_OVER broadcast with standings: results show
  immediately instead of waiting for mirror convergence.
- Starting colours restored on return-to-lobby and match start; READY
  on the results screen returns to the lobby (menu auto-opens the
  online popup on a live connection).
- Client remote proxies are visual-only (no depenetration launches).
- NOTE: shipped with a stale version label; corrected in 0.7.3.

## [0.7.1] - 2026-12-21

### Fixed
- Dev-build label no longer clipped bottom-right: the version label box
  was 224 px wide, too narrow for "Spectrum v0.0.0 (dev build 0000000)"
  (menu and HUD).
- SOLO button restyled dark grey (secondary to the accent ONLINE) per
  author request; still high-contrast on the logo backdrop.

## [0.7.0] - 2026-12-21

### Added
- **Return to lobby / rounds**: the results screen's READY (online)
  sends RETURN — the server re-opens the lobby and broadcasts LOBBY,
  pulling every client back to the lobby view; START then runs a new
  countdown and round (same map for now). test_online plays a full
  two-round match.
- **Paint confirmation splat** at the victim's spot on every client when
  a hit resolves (same-colour shots stay no-ops by rule).

### Changed
- **No bot fill in online matches** (author: bots in a player match were
  unexpected); bot practice stays in offline SOLO.
- Main menu: SOLO is a high-contrast light slab, **ONLINE** (renamed
  from PLAY ONLINE) is the accent primary.
- Ready checkbox/button use an optimistic local echo: the rebuilt roster
  row reflects the click immediately instead of snapping back to the
  stale pre-echo state ("click does nothing" report).
- Results screen in online mode no longer reloads the scene (which
  respawned players on top of each other); READY returns to the lobby.

## [0.6.3] - 2026-12-21

### Added
- **Popup click blocker**: while any popup is open a full-screen dim
  layer swallows clicks, so the SOLO / PLAY ONLINE buttons behind it
  cannot be pressed (author: "prevent clicking on the buttons in the
  background!!").
- Solo popup gets the same visual treatment as the online lobby:
  description line and the accent-styled primary action, renamed
  **START MATCH** to match the lobby flow naming.

## [0.6.2] - 2026-12-21

### Fixed
- Lobby checkboxes are visible on every row: the theme's unchecked box
  was near-invisible on disabled rows, so waiting players showed no
  ready state. Custom 16x16 glyphs (box always drawn, checked when
  ready) in per-row ink — black on the inverted self-row, the player's
  colour elsewhere. Colours unchanged.

## [0.6.1] - 2026-12-21

### Changed
- Lobby roster: every player's name shows their starting colour
  (disabled rows were drawing the disabled theme grey — now the colour
  is overridden for disabled fonts too). The current player's row is
  inverted: black text on their colour background, and stays first in
  the list.

## [0.6.0] - 2026-12-21

### Added
- **Player name persists between sessions**: localStorage on web (JS
  bridge singleton, looked up by name so native builds parse fine),
  with a user:// ConfigFile fallback on every platform. The menu
  prefills the stored name; joining saves it.

## [0.5.1] - 2026-12-21

### Fixed
- The NAME field hides once connected: the name is sent at HELLO, so
  editing it after joining silently did nothing (author report). Edit
  it before joining; the field vanishes with the join row.

## [0.5.0] - 2026-12-21

### Changed
- **Online lobby popup, state-driven**: disconnected shows name/server/
  JOIN/HOST/CLOSE and hides ready/start/leave; connected hides
  server/join/host/close and the status reads "Connected to <server>".
- **Next primary action stands out**: JOIN → READY → START MATCH gets
  the accent style as the flow advances; the rest stay plain.
- **Roster list**: scrollable (many players fit), current player first,
  one checkbox per player (checked = ready; only your own box is
  clickable), and an "X/Y players ready" counter above START MATCH.
- **Ready state resets on join/rejoin**: a stale READY from a previous
  connection no longer readies you in the new lobby.

## [0.4.2] - 2026-12-21

### Changed
- Server paint log line reads "{shooter} painted {victim} {colour}
  (+points)" — e.g. "player painted Bot 1 magenta (+10)".

## [0.4.1] - 2026-12-21

Patch: the two online-match defects from the live playtest.

### Fixed
- **Players launched off the map**: every client spawned at the shared
  PLAYER_SPAWN, so one player's streamed capsule overlapped the other's
  body and depenetration launched them (roof / outside the arena).
  Online spawns now use each player's roster point, the same scheme
  the server uses for proxies.
- **"The gun looks broken" in first person**: our own model (body + gun
  stalk) rendered in first person, and the aim-pitched gun stalk swept
  the barrel through the camera view when looking around. First person
  now hides our model (reticle, splats and remote players carry the
  view); third person keeps the full model with the pitched gun.
- Server logs name colors instead of indices: "player joined (ws 1,
  color red)", "Bot 1 owns azure now". The palette is a fixed set of
  32 golden-angle hues, so its 32 names are pinned per index
  (GameConfig.PALETTE_NAMES) — exact and collision-free.

## [0.4.0] - 2026-12-20

The online-match stability pass: lobby flow you control, honest ball
ownership, and a menu that matches the logo.

### Added
- **Lobby countdown**: START MATCH is the only start trigger; pressing
  it arms a 10 s countdown broadcast to every lobby ("match starting
  in N..."), cancelled if anyone un-readies or leaves. Auto-start is
  gone entirely (author insistence).
- **HOST / invite panel** in the online popup: browsers cannot listen
  (ADR-0014), so hosting = dedicated server + shareable address, with
  a reachability probe and copy-to-clipboard invite.
- **Server event log** (`[server]` prefix): joins, ready/unready,
  leaves, match start, every paint (players and bots), match over.
- **Menu rebuild**: fullscreen logo backdrop with the slanted SOLO /
  PLAY ONLINE buttons overlaid on it; SOLO and PLAY ONLINE config
  popups; dev-build label now carries the source commit
  (`Spectrum v0.4.0 (dev build <hash>[-dirty])`, baked by
  tools/export.sh into scripts/build_info.gd).
- Client mirror re-syncs on roster broadcasts (bots fill after the
  scene starts).

### Fixed
- **Two paintballs per shot** (red + white): the shooter rendered its
  local cosmetic ball AND the server's broadcast of its own shot; and
  broadcast balls rendered white because paint_color was assigned
  after add_child (the visual material is built in _ready from it).
  BALL messages now carry shooter_ws and the shooter skips its own;
  colors are set before the node enters the tree.
- **Bots never got hit**: bot paints mutated server state but the
  PAINT broadcast only hooked connected players' proxies — bots now
  broadcast paints like everyone else.
- Grey-screen menu (a GDScript parse error in the web main scene,
  invisible to suites that never load it); scrollable results overlay
  for long standings; join-failure feedback instead of an endless
  "connecting...".
- Test suites bind their own ports (7896-7898) so a live server on
  7899 cannot break them.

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