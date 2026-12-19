# Spectrum

> More fun than watching paint dry

A multiplayer paintball game: every player starts with a unique colour from
the colour spectrum. Shoot paintballs to paint other players — whoever gets
hit joins the shooter's colour. The match continues until every player is the
same colour. Points are awarded for painting players (and lost for getting
painted), with streak bonuses for painting 3, 5, and 10 players in a row.

This repository is a ground-up rebuild of the original 2023 Unity WebGL game,
based on reverse-engineered reference builds (see ADR-0001).

## Status

**Phase 0 — project scaffold (v0.1.0).** The game itself lands with the
v0.2.0 offline vertical slice; online multiplayer follows in v0.3.0.

- **Engine:** Godot 4.7.2 (GDScript, Compatibility renderer)
- **Targets:** Web (browser), Desktop (Windows/Linux/macOS), dedicated server
  (LAN & VPS), offline listen-server mode
- **Multiplayer:** server-authoritative dedicated server over WebSockets
  (Godot high-level multiplayer API)

## Documentation

- [Architecture Decision Records](docs/adr/) — why the project is the way it is
- [Changelog](CHANGELOG.md) — what shipped, per version

## Development

Requires [Godot 4.7.2](https://godotengine.org) (GDScript build).

```sh
# Import/verify the project headlessly
godot --headless --import --path .

# Run the project
godot --path .
```

The `Reference/` directory holds the original 2023 WebGL builds used to
recover the game's design; they are analyzed, not built (gitignored).