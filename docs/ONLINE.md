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
  10 minutes, host choices 2/5/10/15/unlimited), online bot fill, and
  whether player voting is allowed (`Allow player votes`, default ON).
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

## Lobby voting

When **Allow player votes** is enabled, non-host active players can click
**Map**, **Round** or **Bots** in the lobby and pick a different value.

- Selecting a value opens a confirmation in the bottom vote bar. Pressing
  **Y** confirms and starts the vote with the initiator counted as YES.
  Pressing **N** at confirmation cancels without creating a vote.
- The vote is shown in a non-blocking bar at the bottom of the screen for
  **30 seconds**. All active human players in the lobby (including the host)
  can press **Y** or **N**; changing a vote updates the tally.
- Bots and spectators do not vote.
- Only one vote can be active at a time.
- **50% threshold:** the first side to reach `ceil(active_human_players * 0.5)`
  resolves the vote immediately. YES passes and applies the setting; NO fails.
  If neither threshold is reached in 30 seconds, the vote fails.
- Passing a vote applies only that setting (map, round timer, or bot count),
  updates the lobby, and briefly flashes the changed control in colour.
- Late joiners receive the active vote snapshot and count as eligible voters.
  A disconnect removes that ballot and re-evaluates the threshold.
- Host direct setting changes, the countdown starting, the match starting,
  or turning voting off cancel an active vote.
- Hosts turn voting on/off from the host lobby checkbox, the pre-host setup
  screen, or `--voting=0|1` on a dedicated server.

## Dedicated server (optional)

    export/linux-server/spectrum_server.x86_64

or from a source checkout:

    godot --headless --path . res://scenes/server.tscn

Useful server CLI flags (after `--` when running the project):

    --port=8001 --discovery-port=8002 --server-name="Party Server"
    --map=discovery|podbay|habitat|cargo|decks|spire|random --round-seconds=600 --bots=0 --mode=color_war     --countdown-seconds=3 --voting=1 --results-auto-ready-seconds=30

A host or dedicated server defaults to the **Random** map and **0 bots** when
`--map` / `--bots` are not supplied. The host setup panel also starts on
Random and 0 bots, and the default player name comes from the computer's
login username (persisted names still win).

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
  countdown. If nobody acts first, the results screen counts down from
  **30 seconds** and then auto-readies every active player back into the
  lobby, promoting waiting spectators and starting the next all-ready
  countdown automatically.
- **Random map:** choose **Random** in the host setup or host lobby map
  selector (or vote for it as a guest). The setting stays on Random while
  each round resolves to a concrete ship map, avoiding the immediately
  previous map so auto-ready chains keep cycling through different maps.

## What is authoritative where

- **Server**: match rules, hit resolution, paint events, scores, cumulative
  total scores and host score reset, roster, cosmetic head/livery selections,
  map switch, round timer, bot AI (including the 5 s match-start firing grace
  period), paintball simulation, and powerup pads / active effects (fixed map
  pads, random types, 5 s respawn, validated Cluster/Rapid fire and Shield
  ricochets). During the results screen the server stops state broadcasts so
  clients keep the final match colours on players and bots while the next
  round's starting palette is staged for the lobby.
- **Client**: its own movement (streamed to the server at 60 Hz), visual
  simulation of balls and splats (cosmetic), HUD from a mirrored roster, and
  display-only pickup mirrors synced by `POWERUPS` snapshots.

A cheating client can lie about its position; v1 accepts that (LAN /
trusted-friends scale). Paint resolution never trusts the client.

## Protocol

Binary WebSocket frames: envelope `[protocol_version: u8][opcode: u8]
[payload]`, little-endian fields, length-prefixed UTF-8 strings,
palette-index colours and float32 positions/angles. Protocol version 11
adds cumulative `total_score` fields to roster rows and `MATCH_OVER`
standings plus the host-only lobby `RESET_SCORES` message; head/body style
indices remain in `HELLO`, roster rows and `STYLE`. The server validates
and rebroadcasts the roster. All message encoding/decoding lives in
`scripts/net/protocol.gd`. LAN discovery is JSON over UDP (port 8002).
