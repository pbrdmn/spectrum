# 0004 — WebSocket as the universal transport

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

Browser clients cannot open raw UDP/TCP sockets — only WebSocket and WebRTC.
LAN sessions may mix desktop clients and browser players in the same match.
Godot offers `ENetMultiplayerPeer` (UDP), `WebSocketMultiplayerPeer` (TCP),
and `WebRTCMultiplayerPeer`; the high-level MultiplayerAPI (RPCs,
`MultiplayerSynchronizer`, `MultiplayerSpawner`) works with any of them.
Only one peer type can back the MultiplayerAPI per process.

## Decision

**WebSocket everywhere** — native desktop clients, browser clients, and the
dedicated server all use `WebSocketMultiplayerPeer` with Godot's high-level
multiplayer API. Rationale:

- One transport = one code path; mixed LAN sessions (desktop + browser in the
  same match) work without bridges or multiplexing.
- On LAN, TCP latency is a non-issue (<1 ms, negligible packet loss), so the
  usual "UDP is better for games" argument doesn't apply here.
- LAN uses `ws://` (no TLS needed on a trusted local network); public/hosted
  play uses `wss://` (required for HTTPS-served pages).

`ENetMultiplayerPeer` remains a future option via a server
`--transport=enet` flag for native-only, latency-sensitive sessions — not
core now.

## Consequences

- The server needs TLS termination for public play (Caddy/nginx reverse proxy
  or Godot `TLSOptions`) — deferred to the deploy phase.
- All state sync rides TCP: no head-of-line blocking concerns at this scale
  (≤32 players, casual tick rates).
- Browser page hosting must allow `wss:` in its Content Security Policy.