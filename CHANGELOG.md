# Changelog

All notable changes to this project are documented here.

Versions follow the scheme in [ADR-0012](docs/adr/0012-versioning-and-compatibility.md):
**minor** = new features · **patch** = fixes only · **major** = breaking changes
(new builds not compatible with previous builds).

## [0.1.0] - 2026-12-19

### Added
- Godot 4.7.2 project scaffold (GDScript, Compatibility renderer, web-first).
- Placeholder main scene that displays the configured game version.
- Architecture Decision Records — 13 initial ADRs in `docs/adr/` covering
  rebuild context, engine choice, network architecture, transport, delivery
  targets, gameplay rules, powerups, color system, bots, player model &
  visual layers, retro-sci-fi maps, versioning, and the ADR practice itself.
- Versioning mechanism: `application/config/version` in `project.godot`,
  this changelog, and git tags per version.
- Export presets: Web, Linux desktop, Linux dedicated server.

[0.1.0]: https://github.com/brdmn/spectrum/releases/tag/v0.1.0