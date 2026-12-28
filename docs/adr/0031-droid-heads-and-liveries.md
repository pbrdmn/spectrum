# 0031 — Droid head styles, liveries and Bot Style preview

- **Status:** Accepted
- **Date:** 2026-12-28
- **Amends:** ADR-0018 (player model presentation) and ADR-0014 (roster sync)

## Context

Players wanted more visual identity while keeping the rolling-sphere droid
format and the single forward-facing eye/ paintball blaster. The existing
model had one dome head and one Circles pattern. They asked for selectable
head silhouettes and body/head liveries, saved with the player name, plus a
lobby **Style** button opening a **Bot Style** popup with a 3D preview and a
colour-preview slider. They later asked that the preview be draggable to
adjust the viewing angle.

## Decision

- **Shared registry:** `BotCustomization` owns stable string IDs, display
  names, defaults and cycle helpers for heads and liveries.
  - Heads (classic Star Wars-style droid silhouettes, with the eye lens
    mounted forward so no silhouette or trim ring can obscure it): Dome,
    Cube (GNK
    power-droid rounded utility box), Mohawk (battle-droid swept crest),
    Plate (astromech flat-topped disc), Wedge (MSE mouse-droid wedge),
    Canopy (astromech dome with rim), Antenna (probe-droid mast and beacon),
    Crown (traditional band with tapered crenellations and jewel studs all
    around the circumference), and Birthday Cake (frosted two-tier cake with
    icing scallops, five candles, wicks and glowing flames).
  - Liveries: Circles, Checkerboard, Racing Stripes, Digital Camo,
    Chevrons, Hex Grid, Splatter.
  - **Random** is the first selectable choice for both Head and Body and the
    default; selections persist as `"random"` and resolve to a concrete style
    deterministically from the player state id so server, local player and
    remote clients all render the same roll. The Style preview uses a fresh
    preview seed when Random is opened or cycled onto.
- **Model:** `PlayerModel` builds every head silhouette once and toggles
  visibility. The default `HeadDome` node/geometry stays exact. The eye
  mount, gun and shared muzzle constants never move, so gameplay and aim
  behaviour are identical for every head. Kamikaze paint overlays are built
  per head style and follow the selected silhouette.
- **Shaders:** one pattern shader gains a `skin_mode` uniform. Mode 0 keeps
  the original Circles body/head look; modes 1–6 implement the new liveries
  in object-direction space so they work across spheres, rounded boxes,
  cylinders and composite heads. The revised liveries use front-centred
  longitude for clean front alignment, two/three tones derived from the
  player colour and light grey, and droid-inspired graphics: hangar
  checkerboard, podracer twin stripes, clone-trooper block camo, rank
  chevrons, droid plating honeycomb and outlined paint splats. Colour
  crossfade (`prev_accent`/`color_mix`), impact flash and glow remain
  shared.
- **Preview:** `BotStylePreview` is a `Control` hosting a `SubViewport` and
  linear-filtered `TextureRect` with its own world, studio key/fill/rim
  lights, shadow-casting key light, camera and `PlayerModel`. The viewport
  renders supersampled (2–4×) with 4× MSAA + FXAA, and frames the full
  height range from floor to tall crown/cake heads. Dragging orbits the
  camera (mouse and touch, pitch clamped, double-click/RESET VIEW restores
  the default three-quarter front angle); the model stays front-facing.
- **Modal backdrops:** all menu modals share the main menu's animated
  gradient shader as a fully opaque, click-blocking full-screen backdrop;
  the Style modal has its own backdrop layer above HOST/JOIN/lobby so only
  one modal panel is visible at a time.
- **Lobby UI:** **STYLE** buttons sit beside the HOST and JOIN name inputs
  and in the connected lobby actions row. The popup shows `< Head >` and
  `< Body >` cycling controls, the preview and a colour-preview slider. The
  slider defaults to the player's assigned roster colour when connected and
  only previews; it never changes the lobby-assigned match colour.
- **Persistence:** head/body IDs are saved in the existing player profile
  (`user://spectrum.cfg` `[player] head/body` and localStorage keys), loaded
  by the menu into `GameFlow`.
- **Network:** protocol version bumps to 10. `HELLO` and roster rows carry
  head/body indices; a new `STYLE` client→server message updates a connected
  player's choices and the server rebroadcasts the roster. `PlayerState`
  carries the normalized style IDs; `Player.setup`, remote proxies and
  client roster sync apply them to live models.
- **Bots:** bots use the default Dome/Circles style for now.

## Consequences

- Customisation is cosmetic only: collision, head pivot, eye height, muzzle
  position, aim arcs and shot resolution are unchanged.
- Old profiles without style keys fall back to Dome/Circles.
- Mixed protocol v9/v10 builds are rejected by the existing exact-version
  check; update clients and servers together.
- `test_customization` verifies all heads, liveries, Kamikaze overlays,
  preview drag/clamp/reset, popup behaviour and persistence; `test_net` and
  `test_online_client` cover protocol and live sync.
