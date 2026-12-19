# 0013 — ADR practice

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

The rebuild involves many decisions (engine, architecture, rules, art,
versioning). Without a record of *why*, future changes will re-litigate them
or drift from the agreed design. The author asked for decisions and rules to
be documented as ADRs (Architecture Decision Records).

## Decision

- Significant decisions and rules are recorded in `docs/adr/` as numbered
  files: `NNNN-title.md`.
- Format: **Status** (Proposed / Accepted / Superseded by NNNN), **Context**,
  **Decision**, **Consequences**. Short and decision-focused.
- ADRs complement — not replace — `CHANGELOG.md`: ADRs capture *why* and the
  *rules*; the changelog captures *what shipped, per version*.
- Superseded decisions are marked "Superseded by NNNN" and kept (history
  stays auditable); they are never deleted.
- Rule-affecting versions reference the relevant ADR in the changelog entry
  (e.g., a scoring change cites ADR-0006).
- Any significant decision made during development gets a new ADR — the
  initial 13 (0001–0013) were written from the planning phase, before code.

## Consequences

- The repo is self-documenting: engine, architecture, rules, art, and
  versioning rationale are all auditable from `docs/adr/`.
- Contributors (human or agent) have a single place to check "why is it like
  this?" before changing it.