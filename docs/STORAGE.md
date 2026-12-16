# Reifying statements in PostgreSQL

Reification gives a proposition a node in an ordinary pglpg graph. A reference can now be cited, discussed or used in another statement. Reification establishes no direct fact about the subject.

## Declare the schema

Call `vocabulary.declare_on(self)` inside `Pglpg::Graph.define`. The application supplies its domain nodes, visibility and write policies, and any application columns. Every subject and object label used by the vocabulary must be declared. The companion supplies the abstract label `Statement`. Declare `Concept` when a main value or qualifier uses `:concept`. Subtypes are allowed.

The [complete tenant-scoped example](../examples/postgresql.rb) creates fixture tables inside a transaction, writes both a location and a count, reads them back and rolls the transaction back. Run it against a dedicated PostgreSQL 18 test database.

```sh
createdb pglpg_statements_test
export PGLPG_STATEMENTS_DATABASE_URL=postgresql:///pglpg_statements_test
bundle exec ruby examples/postgresql.rb
```

Use the graph's ordinary storage migration for persistent deployments. Declare the statement schema once per graph. The DSL generates role labels from **all** registered versions. Reserve these names in the host graph.

| Graph element | Contents |
| --- | --- |
| `Statement` | Abstract node with `property_id`, `definition_version` and ordered qualifier slots |
| `ScalarStatement` | Concrete subtype with a required lossless `scalar` value and numeric projections for quantities |
| `EntityStatement` | Abstract subtype for an object link |
| `EntityStatement_Location` | Example concrete subtype generated for a declared object label |
| `SUBJECT_Incident` | Directed link from a statement to an Incident or subtype |
| `OBJECT_Location` | Directed link from an EntityStatement_Location to a Location or subtype |
| `QUALIFIER` | Directed link to a Concept, with a string `qualifier` and zero-based integer `position` |

## Write and read

```ruby
# Given the application's vocabulary, context and visible refs
session = vocabulary.for(context, storage: :graph)
place = session.build(subject: incident, property: :occurred_at, value: cedar_hill)
count = session.build(subject: incident, property: :injured_count, value: 5)

place_ref = session.reify(place)
count_ref = session.reify(count)
session.find(place_ref).statement == place # => true
session.find(count_ref).statement == count # => true
```

Each call to `reify` returns a fresh `Pglpg::Ref`. The location occupies one statement node with subject and object edges. The count occupies one statement node with a subject edge. Its `amount` is a decimal property on the statement. There is no node for the number five and no direct Incident-to-Location fact edge.

`session.find(ref)` returns an immutable `Pglpg::Statements::Record` with `ref` and `statement`. The adapter rebuilds the statement using the stored definition version. Use the returned node ref directly wherever a property declares `subject :Statement` or `object :Statement`.

The graph adapter supports independent reification and lookup. It raises `StorageRequired` for `find_or_create`. A host adapter can implement canonical reuse. S06 covers concurrency-safe reuse in the graph adapter.

## What is stored

The [value codec](VALUES.md) preserves exact literal spellings, bounds, estimates, dates and units. The additional typed fields `amount`, `lower_bound`, `upper_bound`, `unit` and `approximate` reflect source quantities. They use the submitted unit. Unknown and no-value markers use the scalar representation even on a node-valued property.

The paired lists `qualifier_names` and `qualifier_values` retain order and repetition. Scalar entries use the value codec. A blank slot requires one visible `QUALIFIER` edge at that position, with the same qualifier name. An actual empty string has a nonempty encoding. No subject, object or qualifier node ID is embedded in the scalar payload.

## Transactions and access

Each reification uses a transaction on the graph's connection. Inside a caller transaction it uses a savepoint. A refused endpoint or late qualifier write rolls back every write for that occurrence. The caller can rescue the failure and continue its own transaction. Successful writes remain subject to the caller's final commit or rollback.

The graph adapter uses the supplied viewer context for every read and write. A host with required application columns can bind an explicit adapter.

```ruby
attrs = { tenant_id: current_tenant.id, classification: report.classification }
storage = Pglpg::Statements::GraphStorage.new(node_attrs: attrs, edge_attrs: attrs)
session = vocabulary.for(context, storage: storage)
```

Choose attributes from authorized application state. The host must protect the statement node itself, including embedded scalars and qualifier names, and its structural edges. A raw graph query can read every property on a node that its viewer is permitted to see.

Use the adapter as the writer for generated types. The graph schema enforces endpoint labels and scalar fields. The adapter maintains cross-row cardinality and ordered slot invariants. The host's write policy should prevent arbitrary mutation of these records. Adding a second object edge through an unrestricted low-level writer can violate the representation.

A missing, unrelated, hidden or incomplete statement returns `nil`. The adapter requires a visible subject, exactly one visible object for entity statements, every expected reference qualifier and consistent typed projections. Missing definitions or malformed values also yield `nil`. Wrong-graph or edge refs raise `ValidationError`. Database and budget errors propagate. The adapter never treats a truncated qualifier result as complete.
