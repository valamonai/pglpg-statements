# Changelog

## 0.1.0.pre.1 (unreleased)

### Added

- Versioned property definitions, localized aliases and exact historical lookup. Both write methods use the recorded version.
- Typed in-memory round trips via `Statement#to_attributes` and structured `ValidationError` codes and field paths.
- Independent vocabulary and immutable statement builder for node references, exact integer quantities and typed qualifiers.
- Separate `reify` and `find_or_create` entry points with explicit host storage, including statement node refs as subjects and objects.
- Incident and library examples, an isolated consumer install check and CI pinned to public pglpg 0.5.0.
