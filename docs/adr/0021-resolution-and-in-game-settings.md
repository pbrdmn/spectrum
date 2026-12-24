# 0021 — Resolution setting and in-game ESC settings overlay

- **Status:** Accepted
- **Date:** 2026-12-24
- **Extends:** ADR-0012 (menus), ADR-0014 (online play — no pause)

## Context

Display settings exposed window mode/fullscreen, VSync, quality and render
scale but no explicit window resolution or auto detection. Players also had
to leave a match to change live-safe options such as audio, crosshair, HUD
visibility or window resolution. The author asked for a Resolution setting
(**720p / 1080p / auto-detect display resolution**) and for **ESC** to open
a settings menu in-game containing only settings that can be changed
mid-game, with no pause.

## Decision

- **Resolution:** `GameSettings.RESOLUTION_NAMES = ["Auto (Display)",
  "720p (1280x720)", "1080p (1920x1080)"]`, persisted as `resolution_mode`
  (default `0` Auto). `resolve_window_size(mode, display_usable)` is pure:
  720p/1080p return their preset clamped to the usable display preserving
  16:9; Auto returns the largest 16:9 window fitting the usable display.
  `apply_display()` sets the window size and centres it in windowed mode;
  fullscreen modes keep the native display resolution. The setting is
  remembered for returning from fullscreen.
- **In-game overlay:** `InGameSettings` CanvasLayer mounted by `game.gd`.
  `game._input` toggles it on `KEY_ESCAPE` (works even on results and while
  spectating). While open: `GameFlow.settings_open = true`, mouse cursor is
  visible, and `PlayerController` (`_get_wish_direction`, `_wants_jump`,
  camera toggle, mouse look), `GameHUD` shortcuts and fire input are gated;
  the scene tree is never paused, so online and offline matches continue.
  Closing restores capture unless on results/spectating, where the cursor
  stays visible.
- **Mid-game safe subset:** Resolution, Window Mode, Fullscreen, V-Sync,
  audio volumes, Crosshair, Scoreboard HUD, Camera View. Quality Preset,
  Render Scale, MSAA, Shadows, SSAO, Fog, Glow and Reset Defaults remain
  menu-only because map lighting/environment is built once at scene load.
  `PlayerController` listens to `GameSettings.changed` so camera view
  changes apply live alongside crosshair/scoreboard/audio/display.
- **Shared UI details:** `ThemeKit.checkbox_icon()` / `style_checkbox()`
  provide the custom visible unchecked/checked box icons to both the menu
  and in-game overlay.
- **Leave Game:** the overlay emits `leave_requested`; `game.gd` closes the
  overlay without recapturing the mouse and calls the existing
  `GameHUD._request_main_menu()` flow. Offline/non-host clients return to
  the menu and disconnect as appropriate; a host with connected guests gets
  the existing end-session confirmation dialog before leaving.

## Consequences

- Windowed resolution choices are persisted and tested headlessly via pure
  mapping helpers; fullscreen remains native display resolution.
- ESC opens a non-pausing live settings overlay; quality/effects changes
  still require the main-menu settings screen (and a map reload).
- `test_settings` (50 checks) and `test_in_game_settings` (24 checks) cover
  resolution, overlay behaviour, live changes and input/mouse state.
