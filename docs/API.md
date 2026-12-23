# Public contract

## Boundaries

- **pglpg** owns graph schemas, node and edge references, visibility, query execution and PostgreSQL storage.
- **pglpg-statements** describes propositions. Its vocabulary and statement values are independent of any particular graph schema or viewer. A session binds them to a pglpg context.
- **pglpg-knowledge** is a consumer that owns claims, evidence, source attribution, provenance, review and accepted views. It is outside this gem's dependency graph.
- **The application** defines properties and labels, chooses identity domains and authorization policies, and decides what counts as evidence.

## Vocabulary and values

`Pglpg::Statements.define { ... }` returns an immutable vocabulary. Each `property :name, version: 1` takes a subject label and exactly one object label or datatype. Use symbols for identifiers. Labels and descriptions accept translations such as `label en: "Location", fa: "مکان"`. Display text can change independently of the property name.

`vocabulary.build(subject:, property:, value:, qualifiers: {})` returns a frozen `Statement`. Its readers are `subject`, `main_value`, `qualifiers`, `definition_version`, `property` and `value`. The main value and each qualifier are `PropertyValue` objects with `property` and `value` readers. Use the builder to validate inputs.

| Declaration | Accepted input | Result |
| --- | --- | --- |
| `object :Location`, `object :Statement` or another node label | Same-graph node ref | `Pglpg::Ref` |
| `datatype :quantity` | Integer, finite BigDecimal or `Values.quantity(...)` | `Quantity` with optional unit and bounds |
| `datatype :boolean` | Ruby `true` or `false` | Boolean |
| `datatype :string` | String | Frozen string |
| `datatype :date` | Date or `Values.date(...)` | Frozen Date or `CalendarDate` |
| `datatype :coordinates` | `Values.coordinates(...)` | `Coordinates` with an optional angular precision |
| `datatype :datetime` | Time | Frozen time |
| `datatype :concept` | Same-graph node ref | `Pglpg::Ref` |

A declared unit supplies a missing unit. A conflicting unit raises `ValidationError` unless the property declares an exact conversion. Passing `nil` is invalid. All value positions allow `Values.unknown` and `Values.no_value`. Subjects always require node refs. See [typed values and JSON](VALUES.md) for counts, uncertainty, source calendars, precision and the codec.

Boolean values work as main values and qualifiers. Strings and numbers are rejected. The codec tags the literal as `boolean` and retains its JSON Boolean value. Filtering with `where(value: false)` excludes unknown, no-value and true statements.

Use `subject :Person` with `object :Person, symmetric: true` for an unordered pair. Both labels must be identical. The lower numeric node ID becomes the subject in the built statement, codec, scope, graph links and canonical key. This applies only to pairs of node references. For unknown or no-value statements the supplied subject is retained. Other properties remain directed.

Queries filter **stored roles**. For a known pair, build the statement first and use its normalized subject and value in the query. To find all neighbors of one node, search both roles and deduplicate by statement reference. Use a new definition version when changing symmetry or replacing text with a Boolean.

Declare qualifiers on the enclosing property. Pass a hash for a single value per name. To retain repetitions and order, use an array.

```ruby
# The incident example declares both :population and :as_of.
qualifiers = [
  vocabulary.property_value(:population, children),
  vocabulary.property_value(:population, adults),
  vocabulary.property_value(:as_of, Time.utc(2026, 12, 15, 18))
]
count = vocabulary.build(subject: incident, property: :injured_count, value: 5, qualifiers:)
```

A standalone qualifier name must have one unambiguous datatype among current definitions. Use `definition.qualifier_value(:edition, "First")` for a specific property version. Building performs no reads. Storage checks the declared labels because a bare node ref carries no label.

## Definition history

Register each supported version in the same vocabulary. A symbolic property ID and positive integer version uniquely identify a definition. New builds default to the highest version, regardless of declaration order. Keep old declarations available as long as their statements need to be read.

| Call | Result |
| --- | --- |
| `vocabulary.versions_for(:extent)` | Registered versions, sorted ascending |
| `vocabulary.definition_for(:extent)` | Latest `PropertyDefinition` |
| `vocabulary.definition_for(:extent, version: 1)` | Exact historical definition |
| `vocabulary.build(..., definition_version: 1)` | Statement validated under version 1 |
| `vocabulary.build(**statement.to_attributes)` | An equal statement with the original typed values, qualifier order and version |

The [versioning example](../examples/versions.rb) changes a book's extent from a string to a page count. The edition qualifier also changes type. Both write methods revalidate against the recorded version and pass that exact definition to storage. An unavailable version fails explicitly.

Use `definition.main_value(value, graph: graph.name)` to validate and snapshot a main `PropertyValue` without a subject. A definition exposes `id`, `version`, `subject`, `object`, `symmetric`, `datatype`, `unit`, `integer`, `minimum`, `conversions`, `qualifiers`, `ordered_qualifiers`, `scope`, `labels`, `descriptions` and `aliases`. Declare translations using locale symbols and strings. Aliases take arrays, for example `aliases en: ["Page count", "Length"]`. Metadata is copied and frozen. Statements store the ID and version independently of display text.

`to_attributes` returns a fresh Ruby hash containing typed objects for the builder. This is an in-memory round trip. Use [Codec](VALUES.md) to serialize a statement to JSON with the original definition version. Treat published definitions as immutable. The registry can detect duplicate versions within a declaration, but it cannot detect a historical declaration being rewritten between deployments.

## Validation errors

`Pglpg::Statements::ValidationError` inherits from `ArgumentError`. Use its symbolic `code` and frozen `path` to associate an error with a field. A repeated qualifier uses its zero-based array index. Definition errors start with the property ID and version when available.

| Example | Code | Path |
| --- | --- | --- |
| Unregistered version | `:unknown_version` | `[:definition_version]` |
| Text in a quantity field | `:invalid_value` | `[:value]` |
| Edge used as a subject | `:invalid_ref` | `[:subject]` |
| Undeclared qualifier in a hash | `:unknown_qualifier` | `[:qualifiers, :role]` |
| Invalid second qualifier | `:invalid_value` | `[:qualifiers, 1, :as_of]` |
| Repeated subject declaration | `:duplicate_declaration` | `[:extent, 1, :subject]` |
| Both object label and datatype | `:invalid_definition` | `[:extent, 1, :value]` |

## Semantic identity and comparison

Use `vocabulary.canonicalize(statement)` for normalized bytes and `identity_key` for a versioned key with a SHA-256 digest. `scope_key` excludes the candidate value and returns nil if a required separator is missing. All three accept an optional `domain:` argument.

Use `vocabulary.compare(left, right)`, `equivalent?` and `compatible?` within one authorized domain. See [identity and comparison](IDENTITY.md) for the five outcomes, exact conversion factors and qualifier settings. Ruby equality continues to compare original values and qualifier order.

## Binding and reification

Use `vocabulary.declare_on(self)` in the graph DSL and `vocabulary.for(context, storage: :graph)` for reification, lookup, canonical reuse and queries. See [PostgreSQL storage](STORAGE.md) for the generated schema, application columns and rollback behavior.

`vocabulary.for(context, storage: adapter)` returns a session bound to a `Pglpg::Context`. Its `build` method also checks the context graph. Binding without an adapter allows building. A write then raises `Pglpg::Statements::StorageRequired`.

| Method | Intended identity | Result |
| --- | --- | --- |
| `session.reify(statement)` | Fresh occurrence on every call | New node ref |
| `session.query(property, definition_version: nil)` | [Query one property](QUERIES.md) using the latest or a specified definition | Lazy, viewer-bound query returning records |
| `session.find(ref)` | Read one visible occurrence | `Record` with `ref` and `statement`, or `nil` |
| `session.find_or_create(statement)` | Reuse by normalized identity in the graph or a supporting host adapter | Existing or new node ref |

A distinct occurrence stays separate from the canonical set. Reification records a proposition without asserting it. Use a returned node ref wherever a declaration permits `subject :Statement` or `object :Statement`. This works at subsequent levels too. An in-memory Statement has no graph identity. Passing one as a node raises `ArgumentError`.

The graph adapter requires the context's trusted writer grant on every `find_or_create` call. The graph-wide default is suitable for one identity domain. To partition reuse, supply `GraphStorage.new(domain: domain, node_attrs: attrs, edge_attrs: attrs)` as the storage adapter. Derive the domain from authorized application state. Keep the same domain for lookup. Independent occurrences have no domain key.

See [canonical reuse](STORAGE.md#canonical-reuse) for the transaction, policy and collision rules and [upgrade and backfill](STORAGE.md#upgrade-and-backfill) before migrating an existing graph.

### Storage boundary

A host adapter can implement `query(context, definition:)`, `reify(context, statement, definition:)`, `find(context, ref, vocabulary:)` and `find_or_create(context, statement, definition:)`. Missing capabilities raise `StorageRequired`. The session revalidates the statement, forwards the original viewer context and checks that the adapter returns a node ref in the bound graph.

The adapter must validate visible node types and permissions, including on canonical hits and referenced statements. It owns atomic writes and identity scope. A hidden record must remain indistinguishable from a missing one. A returned ref alone proves neither authorization nor persistence.

The in-memory example adapter has one viewer and a fixed set of fixture nodes. It validates visible references before looking up the full identity key and uses in-memory counters. It has no concurrency, durability or production authorization guarantees. The gem never selects it automatically.

## Model comparisons

[RDF 1.2 Concepts, section 1.5](https://www.w3.org/TR/rdf12-concepts/) distinguishes a triple term from an assertion of that triple. A reifier can be referenced in further triples. Here the addressable resource is a pglpg node. The gem defines no RDF serialization, IRI mapping, entailment or SPARQL semantics.

[Wikibase's data model](https://www.mediawiki.org/wiki/Wikibase/DataModel) inspired the property-value pair, qualified statements and separation of stable identities from translated labels. A Wikibase statement can carry references and rank. This library keeps evidence and review decisions in the knowledge layer. An application can retain several occurrences of the same proposition, or opt into canonical reuse.

## Release verification

See the [0.1.0 review](RELEASE-0.1.0.md) for compatibility, migration checks, measured query costs and release limitations.
