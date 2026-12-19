# 0002 — Engine: Godot 4.7 + GDScript

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The rebuild needs a browser-first multiplayer engine. Three options were
evaluated in depth:

1. **Unity 6 + Photon Fusion 2.1** — proven WebGL support (Photon's own
   Fusion WebGL sample), managed cloud (lobbies, matchmaking, 100 CCU free
   tier), netcode as a product. Costs: ~10 GB editor install + Unity ID
   login, editor-driven workflow, vendor dependence, CCU caps.
2. **Bevy 0.20 (Rust) + Lightyear** — code-only, fully open source, serious
   netcode (prediction, rollback, lag compensation, browser WebTransport).
   Costs: steepest learning curve, DIY lobby, Bevy's ~3-month API churn.
3. **Godot 4.7** — MIT-licensed, no accounts/licenses, ~100 MB editor, runs
   headless, text-based scenes (`.tscn`), high-level multiplayer API with
   `WebSocketMultiplayerPeer` (documented browser-multiplayer pattern),
   dedicated-server export. Costs: GDScript-only for web export (Godot 4 C#
   cannot export to web), self-hosted server required, web audio limitations.

The deciding factors: the game is simple low-poly 3D needing almost no asset
ecosystem (Godot's weakest area barely matters); the code-only/headless
workflow suits agent-driven development; and no-account/no-license removes
all friction.

## Decision

**Godot 4.7.2 (stable) with GDScript.** GDScript is mandatory: Godot 4 C#
projects cannot export to web (as of 4.7; draft PR unmerged). Compatibility
renderer (web requirement). The unused Photon Fusion AppId
(`7f378a73-20c5-4c97-9dc8-9342b6c3997d`) is harmless and may be kept.

## Consequences

- Zero accounts, licenses, or CCU caps for the engine stack.
- Web export caveats accepted: single-threaded export (default, most
  compatible), audio sample-playback mode with an enable-audio splash,
  background-tab pause (server must tolerate timeouts/rejoins), Safari
  WebGL2 flakiness (target Chromium/Firefox first).
- GDScript instead of C# — a small learning adjustment; design knowledge
  from the original Unity game transfers fully.