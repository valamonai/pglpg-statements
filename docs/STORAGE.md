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
| `CanonicalStatement` | Abstract subtype with a unique key across all canonical statements |
| `CanonicalScalarStatement` | Inherits both `ScalarStatement` and `CanonicalStatement` |
| `CanonicalEntityStatement_Location` | Inherits the generated entity type and `CanonicalStatement` |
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

Use [statement queries](QUERIES.md) to find complete visible records by subject, value, amount and qualifiers. The query API reads both ordinary and canonical statement types using the existing schema.

## Canonical reuse

Use `find_or_create` when several sources should refer to the same proposition. For example, two reports give an injury count of five. Replaying either report returns the first canonical ref. A count of three has its own ref. Calling `reify` still creates a fresh occurrence every time.

```ruby
# The host enables trusted_writer_allowed on Graph.define for authorized importers.
attrs = { tenant_id: context.viewer.tenant_id }
storage = Pglpg::Statements::GraphStorage.new(domain: context.viewer.tenant_id.to_s,
                                              node_attrs: attrs, edge_attrs: attrs)
session = vocabulary.for(context, storage: storage)
first = session.find_or_create(count)
second = session.find_or_create(count)
first == second                       # => true
session.find(first).statement == count # => true on this fresh graph
```

Choose one identity authority per deployment. An application with its own unique claim row can continue to use a host adapter. In graph storage, the only identity authority is the declared key on `CanonicalStatement`. Keep source-specific literals, assertions, evidence and review decisions separately.

- Derive `domain:` from the authorized application context. A nonempty String and the corresponding Symbol name the same domain. Omit it for graph-wide identity. Use a short stable identifier. The key stores the domain name on the node, with the empty string reserved for the graph-wide default. Domain separation supplements the host's visibility and write policies. Use a session bound to the same domain when reading a canonical ref.
- The key consists of `identity_domain`, `identity_version` and `identity_digest`. The [normalized statement](IDENTITY.md#durable-keys) includes the property definition version, subject, typed value and all qualifiers. The identity version tracks the normalization algorithm separately. Only the key fields and the ordinary statement representation are stored. Full canonical content is reconstructed through visible links for verification.
- The first insert owns the scalar spelling, qualifier order, attributes and structural links. A hit reuses them unchanged. Equivalent spellings and unordered qualifier permutations can reuse one ref. A different subject, endpoint, count, qualifier multiplicity or definition version gives a distinct identity. A matching digest with unequal canonical content raises `Pglpg::WriteRejected`. An incomplete or inconsistent record is never repaired during reuse.
- Every call requires `context.trusted_writer`, including a hit. With no grant pglpg raises `Pglpg::NotTrusted`. The [example policy](../examples/postgresql.rb) limits this capability to importers and checks the identity domain against the tenant. Configure policies for the concrete canonical node types and the existing structural links. On reuse, the adapter checks the public insert requests for the proposed node and links against `write_policy.authorize?`. Keep this predicate free of side effects. A missing, hidden or denied target gives the same generic `Pglpg::WriteRejected`. A reader can use `find` without a writer grant.
- At PostgreSQL's default Read Committed isolation, two writers can both miss the lookup. The inherited unique index serializes the competing inserts. Only the winner writes links. On a refused insert the adapter repeats the viewer-scoped lookup, then checks the full identity and permissions. A hidden winner yields no ref. Higher isolation can keep the winner outside a transaction's snapshot. Retry serialization failures at the outer transaction boundary. Avoid automatically retrying policy refusals.

## Upgrade and backfill

1. For new graphs, `graph.storage.create!` installs the key. For an existing graph, reserve the canonical labels above and load the updated vocabulary with all historical definitions. Pause canonical writers. If any previous custom types already use these labels, resolve the name conflicts before migrating.
2. Run `graph.storage.sync_constraints!` on the application connection inside a migration transaction. Check that `graph.storage.label_drift` is empty. Commit before enabling canonical writers. An S05 occurrence has no canonical label or key and needs no row changes. Its ref, labels, links and citations remain valid.
3. To populate canonical identities from selected occurrences, read each authorized original with `session.find(old_ref)`, then pass its statement to `session.find_or_create`. Record the old-to-canonical ref mapping in the host transaction. Retain each occurrence and its provenance. Stop and investigate a missing record, a rejected write or a collision. Replaying the batch reuses committed canonical refs. If a subject or object is itself a statement, keep the original endpoint ref unless an explicit migration changes the intended proposition.
4. Verify distinct identities, qualifier positions and original refs before switching callers. For a later change of domain or normalization rules, plan a versioned migration with the old reader available. Rebuild from the original statements, review collisions and switch consumers together. Never edit immutable key components in place. To roll back the feature, disable canonical writes and retain the schema and refs for existing readers.

## What is stored

The [value codec](VALUES.md) preserves exact literal spellings, bounds, estimates, dates and units. The additional typed fields `amount`, `lower_bound`, `upper_bound`, `unit` and `approximate` reflect source quantities. They use the submitted unit. Unknown and no-value markers use the scalar representation even on a node-valued property.

The paired lists `qualifier_names` and `qualifier_values` retain order and repetition. Scalar entries use the value codec. A blank slot requires one visible `QUALIFIER` edge at that position, with the same qualifier name. An actual empty string has a nonempty encoding. No subject, object or qualifier node ID is embedded in the scalar payload.

## Transactions and access

Each reification or canonical write uses a transaction on the graph's connection. Inside a caller transaction it uses a savepoint. A refused endpoint or late qualifier write rolls back every write for that occurrence. The caller can rescue the failure and continue its own transaction. Successful writes remain subject to the caller's final commit or rollback.

The graph adapter uses the supplied viewer context for every read and write. A host with required application columns can bind an explicit adapter.

```ruby
attrs = { tenant_id: current_tenant.id, classification: report.classification }
storage = Pglpg::Statements::GraphStorage.new(node_attrs: attrs, edge_attrs: attrs)
session = vocabulary.for(context, storage: storage)
```

Choose attributes from authorized application state. The host must protect the statement node itself, including embedded scalars and qualifier names, and its structural edges. A raw graph query can read every property on a node that its viewer is permitted to see.

Use the adapter as the writer for generated types. The graph schema enforces endpoint labels and scalar fields. The adapter maintains cross-row cardinality and ordered slot invariants. The host's write policy should prevent arbitrary mutation of these records. Adding a second object edge through an unrestricted low-level writer can violate the representation.

A missing, unrelated, hidden or incomplete statement returns `nil`. The adapter requires a visible subject, exactly one visible object for entity statements, every expected reference qualifier and consistent typed projections. Missing definitions or malformed values also yield `nil`. Wrong-graph or edge refs raise `ValidationError`. Database and budget errors propagate. The adapter never treats a truncated qualifier result as complete.
