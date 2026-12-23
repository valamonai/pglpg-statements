# Changelog

## 0.2.1.pre.2 (2026-12-23)

- Add GraphStorage#find_canonical_many for batched reconstruction under the caller’s graph visibility rules.

## 0.2.1.pre.1 (2026-12-22)

- Add native Boolean values and qualifiers. Preserve false through indexing, queries, serialization and graph reads.
- Add opt-in symmetric object properties. The builder orders endpoints by node ID before calculating identity or scope.
- New declarations use existing graph storage. Give changed property definitions a new version when keeping existing data.

## 0.2.0 (2026-12-18)

Add scalar statement batch insertion with ordered results and verification of stored values and edges. Requires pglpg 0.6.x. Existing statement identities and storage remain unchanged. No schema migration is required.

## 0.1.0 (2026-12-17)

First standalone release for pglpg 0.5.0. Requires Ruby 4.0 or later. Graph storage requires PostgreSQL 18 or later.

### Upgrading development graphs

- Applications using the original independent occurrence schema must [sync constraints](docs/STORAGE.md#upgrade-and-backfill) before enabling canonical writes. Keep existing refs and any citations. Graphs that already have the canonical key need no schema changes.
- Choose one identity authority. For graph-backed canonical writes, enable the trusted writer grant for authorized importers and use a stable identity domain.

### Fixed

- Preserve the absolute day and canonical identity of historical calendar mappings across serialization. For development data written with a pre-reform mapping, verify the mapped day against the original source before backfill. The previous encoding omitted the calendar reform setting.
- Keep the build Ruby active when verifying the gem in an isolated consumer.

### Added

- [Typed statement queries](docs/QUERIES.md) with viewer-scoped MATCH patterns, batched link loading, deterministic pages and counts over complete statements.
- Concurrency-safe graph `find_or_create` with a domain-scoped key, full identity verification and authorized reuse.
- PostgreSQL statement schema, transactional reification and viewer-scoped lookup using public pglpg operations. Added a PostgreSQL 18 example and integration tests.
- Versioned statement and scope keys, ordered and unordered qualifiers, exact unit factors and five comparison outcomes. The example adapter checks the full canonical identity on reuse.
- Explicit unknown and no-value states, exact decimal literals, estimates, one-sided and two-sided bounds, units and optional count restrictions.
- Source calendar dates, host-supplied Gregorian days, coordinates and precision. A versioned JSON codec round-trips values and statements.
- Versioned property definitions, localized aliases and exact historical lookup. Both write methods use the recorded version.
- Typed in-memory round trips via `Statement#to_attributes` and structured `ValidationError` codes and field paths.
- Independent vocabulary and immutable statement builder for node references, exact integer quantities and typed qualifiers.
- Separate `reify` and `find_or_create` entry points with explicit host storage, including statement node refs as subjects and objects.
- Executable incident, library and financial reporting examples. Clean consumer and performance checks run against public pglpg 0.5.0.
