# Online play

Spectrum is a LAN-party game: desktop clients (Windows/Linux) can host a
session themselves, other clients discover it automatically on the local
network, and a dedicated server remains optional.

## Host a game

Open the game, choose **HOST**, set your name, server name, port, map,
round length and bot count, and press **HOST GAME**. Bots alone are enough
to start a match after the host readies up.

- The client spawns a local headless server child process (same
  executable, `--headless`) and joins it as host.
- Default TCP/WebSocket port: **8001** (use the first free port in
  8001–8010 automatically if busy).
- LAN discovery: UDP **8002**.
- The host controls the lobby settings: map, round timer (default
  10 minutes, host choices 2/5/10/15/unlimited), and online bot fill.
- **Auto countdown:** when every active human player is READY and there are
  at least 2 ready participants counting lobby bots (bots are always ready),
  the server automatically starts the 3 s countdown. Unreadying is locked
  once the countdown starts.
- **Host Start Match:** only the host/server sees the **START MATCH**
  button. Pressing it counts the host as ready and starts the countdown with
  every ready player plus bots; any active players who are not ready become
  spectators for that match and are promoted back into the lobby next round.
  A host needs at least 2 ready participants (including bots). Non-host start
  requests are ignored.
- Leaving to **MAIN MENU** / **LEAVE** ends the hosted session for
  everyone; if other players are connected the host gets a confirmation
  prompt. **READY** on the results screen returns to the lobby and keeps
  hosting.
- The child server self-terminates if the host process exits and
  broadcasts `SHUT_DOWN` when the host ends the session.

## Join a LAN game

Choose **JOIN**:

- LAN games are discovered automatically and refreshed periodically.
- Click **JOIN** on a discovered server.
- Star servers to keep them in **favourites**; previously joined servers
  are remembered automatically. Offline favourites/recent entries remain
  listed for direct connection attempts.
- Direct connect: enter `ws://host:8001` and press **JOIN**.

Mid-match joiners enter as **spectators** and are promoted into the
active roster when the round returns to the lobby.

## Dedicated server (optional)

    export/linux-server/spectrum_server.x86_64

or from a source checkout:

    godot --headless --path . res://scenes/server.tscn

Useful server CLI flags (after `--` when running the project):

    --port=8001 --discovery-port=8002 --server-name="Party Server"
    --map=discovery|podbay|habitat|cargo|decks --round-seconds=600 --bots=0 --mode=color_war     --countdown-seconds=3

A dedicated server advertises on LAN discovery too; the first connected
client receives host controls, promoting the next player if they leave.

## Round rules

- **Colour War**: every player starts with a unique palette colour.
  Hitting a player with a different colour converts them to the shooter's
  colour. A repainted player's colour is locked for 0.5 s (matching the hit
  impact animation): hits in that window splat but do not score or repaint.
  A round ends immediately when all players share one colour, or when the
  round timer expires.
- Round winner is the highest score; ties break by streak, then join order.
- Results → READY returns to the lobby for the next round. Online hosts also
  get a **LOBBY** button that returns them to the lobby without readying, so
  map, round timer and bot count can be changed before starting the next
  countdown.

## What is authoritative where

- **Server**: match rules, hit resolution, paint events, scores, roster,
  map switch, round timer, bot AI, paintball simulation, and powerup pads /
  active effects (fixed map pads, random types, 30 s respawn, validated
  Cluster/Rapid fire and Shield ricochets).
- **Client**: its own movement (streamed to the server at 60 Hz), visual
  simulation of balls and splats (cosmetic), HUD from a mirrored roster, and
  display-only pickup mirrors synced by `POWERUPS` snapshots.

A cheating client can lie about its position; v1 accepts that (LAN /
trusted-friends scale). Paint resolution never trusts the client.

## Protocol

Binary WebSocket frames: envelope `[protocol_version: u8][opcode: u8]
[payload]`, little-endian fields, length-prefixed UTF-8 strings,
palette-index colours and float32 positions/angles. All message
encoding/decoding lives in `scripts/net/protocol.gd`. LAN discovery is
JSON over UDP (port 8002).
