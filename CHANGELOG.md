# Changelog

## 0.1.0.pre.1 (unreleased)

### Added

- [Typed statement queries](docs/QUERIES.md) with viewer-scoped MATCH patterns, batched link loading, deterministic pages and counts over complete statements. No schema change is required for existing S06 graphs.
- Concurrency-safe graph `find_or_create` with a domain-scoped key, full identity verification and authorized reuse. Existing graphs must [sync constraints before enabling canonical writes](docs/STORAGE.md#upgrade-and-backfill).
- PostgreSQL statement schema, transactional reification and viewer-scoped lookup using public pglpg operations. Added a PostgreSQL 18 example and integration tests.
- Versioned statement and scope keys, ordered and unordered qualifiers, exact unit factors and five comparison outcomes. The example adapter checks the full canonical identity on reuse.
- Explicit unknown and no-value states, exact decimal literals, estimates, one-sided and two-sided bounds, units and optional count restrictions.
- Source calendar dates, host-supplied Gregorian days, coordinates and precision. A versioned JSON codec round-trips values and statements.
- Versioned property definitions, localized aliases and exact historical lookup. Both write methods use the recorded version.
- Typed in-memory round trips via `Statement#to_attributes` and structured `ValidationError` codes and field paths.
- Independent vocabulary and immutable statement builder for node references, exact integer quantities and typed qualifiers.
- Separate `reify` and `find_or_create` entry points with explicit host storage, including statement node refs as subjects and objects.
- Incident and library examples, an isolated consumer install check and CI pinned to public pglpg 0.5.0.
