# Online play

Phase 2 (ADR-0014): a dedicated authoritative server plus lobby, with
browser and native clients.

## Run the server

Either the exported dedicated-server binary:

    export/linux-server/spectrum_server.x86_64

or, from a source checkout:

    godot --headless --path . res://scenes/server.tscn

It listens on **port 7899** (TCP, WebSocket), prints
`DBG server listening on 7899`-style startup logs, and runs the match:
map physics, paintball simulation, hit resolution (MatchRules), bot
fill, lobby.

## Join

1. Start the game (web build or native), open the menu.
2. Type a name, check the server address (default
   `ws://localhost:7899`), press **JOIN**.
3. The lobby shows the live roster (your name marked `>`). Press
   **READY** once everyone is ready; any player's start request begins
   the match (bots fill empty slots up to 4 players).
4. On match end the results screen shows the standings and the
   colour-share chart; MAIN MENU returns to the lobby-less menu.

Browsers can join: the web export uses `WebSocketPeer`, which browsers
support as a client. Browsers cannot *listen*, which is why the server
is a separate process (ADR-0014).

## What is authoritative where

- **Server**: match rules, hit resolution, paint events, scores, roster,
  bot AI, paintball simulation.
- **Client**: its own movement (streamed to the server at 20 Hz), visual
  simulation of balls and splats (cosmetic), HUD from a mirrored roster.

A cheating client can lie about its position; v1 accepts that (LAN /
trusted-friends scale). Paint resolution never trusts the client.

## Known limitations (v1)

- No mid-match joins (late joiners get `shutdown` and stay in the menu).
- No host migration (the dedicated server is the only authority).
- No encryption/auth (use on LAN or tunneled; the port is plain WS).
- One server process serves one match at a time.

## Protocol

JSON per WebSocket text frame; message names in `scripts/net/protocol.gd`
(hello/welcome/roster/ready/start_req/input/state/paint/ball/shutdown).
The server side is `scripts/net/websocket_server.gd` (minimal RFC 6455:
handshake, masked client frames, unmasked server frames, fragmentation,
ping/pong, close); the client side is `scripts/net/client_connection.gd`
(autoload `Net`).