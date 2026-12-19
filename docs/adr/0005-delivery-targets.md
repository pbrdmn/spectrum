# 0005 — Delivery targets: web, desktop, dedicated server, LAN, offline

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The originals were WebGL browser builds. The rebuild should keep browser play
as the primary target but also serve LAN gaming (desktop apps + a dedicated
server) and casual offline play, all from one codebase.

## Decision

One Godot project produces four delivery modes:

| Target | Transport | Notes |
|---|---|---|
| **Web** (browser) | WebSocket (`ws://` LAN / `wss://` public) | Single-threaded export, Compatibility renderer |
| **Desktop** (Windows / Linux / macOS) | WebSocket (default) | Native window; keyboard/mouse/gamepad |
| **Dedicated server** (Linux / Windows / macOS) | WebSocket (default) | Headless binary; `--server` flag; optional `--transport=enet` later |
| **Offline / practice** | none (in-process listen server) | Single machine, bots, zero setup |

**LAN play** works three ways: (1) host-from-the-game — a desktop client runs
as listen server and LAN friends connect to its IP; (2) the dedicated server
binary on any LAN machine; (3) browser clients served from any LAN machine
joining the same server. Optional later polish: UDP-broadcast LAN server
browser in the menu.

Hosting for public play: cheap VPS (~$5/mo) or the author's machine, TLS via
Caddy/nginx; web build published to itch.io or similar. Decided in the deploy
phase — nothing to set up now.

## Consequences

- Four export presets from day one (web, linux desktop, linux server; win/mac
  added when templates/toolchains allow).
- Client/server version compatibility matters (see ADR-0012 network
  handshake) — mixed-version builds must be rejected or warned.
- macOS distribution is unsigned unless signing/notarization is added later.