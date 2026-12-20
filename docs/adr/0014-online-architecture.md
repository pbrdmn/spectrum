# 0014 — Online architecture (Phase 2)

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

End goal: playable online with lobbies. Hard constraint: the game runs in
**browsers** (web export), and browsers cannot listen on sockets — so a
listen-server (a player hosting) cannot serve web clients. Godot ships
`WebSocketPeer` (client) but **no WebSocket server**, and its high-level
MultiplayerAPI speaks ENet (UDP), which browsers cannot use either.

## Decision

- **Dedicated authoritative server**: a headless Godot build (the existing
  LinuxServer export preset) runs the match: map physics, MatchRules,
  paintball simulation, hit resolution, bots. It hosts a minimal
  **RFC 6455 WebSocket server in GDScript** (`scripts/net/websocket_server.gd`,
  over `TCPServer`) — no external dependencies, same code path for native
  and web clients.
- **Clients** (browser or native) connect with `WebSocketPeer` and run the
  game scene in client mode: they own their own player's movement (streamed
  to the server ~20 Hz), simulate their own fired paintballs for feel, and
  receive authoritative events (paints, scores, roster, match flow) over
  the WebSocket.
- **Protocol**: JSON objects per message (`scripts/net/protocol.gd`):
  hello/welcome, roster, ready, start, input/state streams, paint events.
  One message = one WebSocket text frame.
- **Lobby**: server collects joins + ready flags; all ready (and >= 2
  players, humans or bots) → `start`; bots fill empty slots at match start.
- **Disconnects**: a dropped WebSocket removes the player (color freed,
  rules updated, roster rebroadcast); server shutdown broadcasts a shutdown
  message so clients return to the menu.
- Hit resolution stays authoritative server-side (ADR-0003 unchanged);
  client-side ball simulation is cosmetic only.

## Consequences

- Browsers can join without any host player; no host migration in v1.
- The WS server implements only what the protocol needs (handshake, masked
  client frames, unmasked server frames, text/binary, fragmentation,
  ping/pong, close) — verified by a loopback test suite.
- Latency: client movement is predicted locally; paint hits resolve on the
  server a round-trip later (acceptable for a paint game at LAN/localhost
  scale; no rollback in v1).