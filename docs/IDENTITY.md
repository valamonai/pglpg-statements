# Statement identity and comparison

The vocabulary compares statements in memory. It revalidates each input using its recorded definition. The [five-report example](../examples/comparison.rb) gives two reports of five people injured, one of three children, a later count of seven, and one report of four people at the original cutoff. They describe **four statements in three comparison scopes**.

```ruby
require_relative "../examples/comparison"

vocabulary = ComparisonExample::Vocabulary
a, b, children, later, four = ComparisonExample::Reports
lower_bound = ComparisonExample::AtLeastThree

vocabulary.compare(a, b)           # => :equivalent
vocabulary.compare(a, lower_bound) # => :compatible
vocabulary.compare(a, four)        # => :disjoint
vocabulary.compare(a, children)    # => :different_scope
vocabulary.compare(a, later)       # => :different_scope

vocabulary.scope_key(a) == vocabulary.scope_key(four)       # => true
vocabulary.identity_key(a) == vocabulary.identity_key(four) # => false
```

## Choose the comparison scope

```ruby
require "pglpg/statements"

registry = Pglpg::Statements.define do
  property :injured_count do
    subject :Incident
    datatype :quantity, integer: true, minimum: 0
    unit :person
    qualifier :population, :concept, scope: :required
    qualifier :as_of, :datetime, scope: :required
  end
end
```

All qualifiers contribute to statement identity. Each name forms a group. Names are sorted. Values within each group are sorted by their typed encoding unless the declaration uses `ordered: true`. Repetitions always count. The original statement and [source JSON](VALUES.md) retain their input order.

| Qualifier option | Effect on comparison |
| --- | --- |
| `scope: :optional` (default) | Partition by this qualifier when supplied. A value on just one side leaves the comparison indeterminate. |
| `scope: :required` | Require this qualifier for comparison. Building the statement without it is allowed. |
| `scope: false` | Keep this qualifier in identity and omit it from the scope. Equal candidate values with different such qualifiers are compatible. |

Choose required separators for a population, observation cutoff or validity window that must be known. Different start or end values produce different scopes, even when the windows overlap. A property with no separators has a defined empty scope. A missing required separator, explicit unknown separator or separator date with unknown precision gives a nil scope key. Never group all nil keys together.

## Comparison results

| Result | Interpretation |
| --- | --- |
| `:equivalent` | Same normalized statement in a complete scope. |
| `:compatible` | Different statements can hold together, for example five and at least three. Keep their separate identities. |
| `:disjoint` | Comparable values describe distinct alternatives or non-overlapping ranges. A property may still allow multiple values. |
| `:different_scope` | Different subject, property or supplied separator values. |
| `:indeterminate` | Missing scope, different definition versions or insufficient information for a comparison. |

`equivalent?` recognizes only `:equivalent`. `compatible?` recognizes both `:equivalent` and `:compatible`. Use `compare` to tell why a predicate returned false. Knowledge owns question grouping, cardinality, conflict policy and review. Applications must select authorized inputs before calling these methods.

## Normalization rules, version 1

- References include the graph and node ID. This also distinguishes separate reifications used as subjects or values. Strings are case-sensitive. Explicit unknown, explicit absence and numeric zero have distinct tags. Unknown against a known value is indeterminate.
- Quantity amounts and bounds use reduced fractions. Decimal signs and trailing zeros remain in the original literals. Missing endpoints stay open. Bounds are inclusive. An estimate without bounds has no assumed tolerance. Matching estimates can be equivalent, while comparison with a different number is indeterminate.
- Use `unit :m, conversions: { km: 1000, cm: "0.01" }` to multiply each supplied amount and bound by an exact factor. Factors must be positive Integers, decimal strings, finite BigDecimals or Rationals. Integer and minimum constraints apply in the declared unit. Unknown units fail validation on a fixed-unit property. A property without a fixed unit accepts different units and returns indeterminate across them. There are no inferred or offset conversions.
- Times use exact instants. Gregorian years and months compare as calendar intervals. A month and a day within it are compatible. A native Date and a source day with an explicit Gregorian mapping compare by day number. Unmapped or imprecisely specified source dates retain their calendar, precision and literal. Unequal opaque dates give an indeterminate result.
- Coordinates retain globe and precision. Unequal coordinates give an indeterminate result because a distance policy would be needed.

## Durable keys

`canonicalize(statement, domain:)` returns a frozen JSON string with the format version, key kind, domain, graph-scoped subject, property ID, definition version, typed value and all qualifier groups. Display metadata and source attribution stay outside this representation. The optional domain is a nonempty String or Symbol. Both forms use the same name. Omit it only when graph-level separation is sufficient.

`identity_key` and `scope_key` accept the same arguments. Each available key has `version`, `canonical` and `digest` readers. The scope key has its own tag and excludes the candidate value and non-separator qualifiers. A statement can have a content key while its scope is incomplete. In that case `compare` stays indeterminate even for identical inputs.

The [graph adapter](STORAGE.md#canonical-reuse) uses the domain, key version and SHA-256 digest for lookup. Always verify the complete canonical bytes before reuse. Key equality includes those bytes even when two digests collide. Canonical content includes the original identifiers and may contain sensitive text. Treat it with the same access controls as the input.

Keep the identity domain stable and derive it from the authorized application context. Compare statements only within one domain. Publish a new property version when changing unit factors or qualifier policy. Changes to the normalization algorithm require a new key format version. Migrate stored keys and scope membership explicitly before switching readers.
