# pglpg-statements

Build a proposition once, then refer to it from another statement. A location can be a graph node and an injury count can be a number. Both use the same Ruby interface.

Version **0.1.0** targets [pglpg](https://github.com/valamonai/pglpg/tree/v0.5.0). The vocabulary and builder work without Rails or a database. The PostgreSQL adapter supports independent reification, canonical reuse and viewer-scoped queries.

## Quick start

From this checkout run `bundle install` and `bundle exec ruby examples/incident.rb`. To try the [0.1.0 candidate](docs/RELEASE-0.1.0.md) locally, copy the verified `pkg/pglpg-statements-0.1.0.gem` to the consumer's `vendor/cache/`, add `gem "pglpg-statements", "0.1.0"` to its Gemfile and run `bundle install`. Publication is a separate maintainer step.

```ruby
require "pglpg/statements"

Vocabulary = Pglpg::Statements.define do
  property :occurred_at do
    subject :Incident
    object :Location
    label en: "Occurred at"
  end

  property :injured_count do
    subject :Incident
    datatype :quantity
    unit :person
    qualifier :as_of, :datetime
  end
end

graph = Pglpg::Graph.define(:incidents) do
  node :Incident
  node :Location
end

incident = graph.ref(:node, 1)
cedar_hill = graph.ref(:node, 2)

place = Vocabulary.build(subject: incident, property: :occurred_at, value: cedar_hill)
count = Vocabulary.build(subject: incident, property: :injured_count, value: 5)

place.value         # => cedar_hill
count.value.amount  # => 5
count.value.unit    # => :person
```

A vocabulary is independent of the graph, the viewer and the storage policy. A ref constructed with `graph.ref` identifies a node by ID. It neither creates the node nor checks who can see it.

## Preserve what a source actually says

```ruby
require "pglpg/statements"

values = Pglpg::Statements::Values
codec = Pglpg::Statements::Codec
count = codec.load(codec.dump(values.quantity(min: 5, unit: :person)))
count.min     # => 5
count.amount  # => nil
count.max     # => nil

distance = values.quantity("1.2300", unit: :km, approximate: true)
distance.amount_literal  # => "1.2300"
```

Use `values.unknown` for an unspecified existing value, `values.no_value` for explicit absence and `values.quantity(0)` for an exact zero. Omit the statement when nothing was reported.

See [typed values and JSON](docs/VALUES.md) or run `bundle exec ruby examples/uncertainty.rb` for a bound, an estimate and a Jalali source date.

## Compare statements

```ruby
require_relative "examples/comparison"

vocabulary = ComparisonExample::Vocabulary
five = ComparisonExample::Reports.first
at_least_three = ComparisonExample::AtLeastThree

vocabulary.compare(five, at_least_three)     # => :compatible
vocabulary.equivalent?(five, at_least_three) # => false
```

Run `bundle exec ruby examples/comparison.rb` to see how five reports yield four statement identities across three scopes. See [identity and comparison](docs/IDENTITY.md) for qualifier ordering, required scope, exact unit conversions and durable keys.

## Keep historical statements readable

A property keeps its ID when labels change. Give changes to its meaning or type a new version and retain earlier declarations. New statements use the highest version. Rebuilding an existing statement uses its recorded version.

```ruby
require_relative "examples/versions"

vocabulary = EditionsExample::Vocabulary
vocabulary.versions_for(:extent)                       # => [1, 2]
vocabulary.definition_for(:extent).datatype            # => :quantity
vocabulary.definition_for(:extent, version: 1).datatype # => :string

original = EditionsExample::Original
restored = vocabulary.build(**original.to_attributes)
restored.value        # => "xi + 524 pp."
restored == original  # => true
```

Run `bundle exec ruby examples/versions.rb` to compare both versions. The [public API](docs/API.md) covers localized aliases, typed qualifiers and structured errors.

## Persist a statement

Declare the generated schema with `Vocabulary.declare_on(self)` inside your graph definition. Bind a viewer context with `Vocabulary.for(context, storage: :graph)`. Each `session.reify(statement)` returns a fresh node ref. Retrieve it with `session.find(ref)`.

For an authorized importer, `session.find_or_create(statement)` returns a single canonical ref across retries and concurrent writers. Two reports of five people injured can share that ref. A report of three gets a different ref. Independent occurrences remain separate.

See [graph storage](docs/STORAGE.md) and the [PostgreSQL example](examples/postgresql.rb) for the trusted writer grant, tenant-specific domains and transaction boundaries. For an existing graph, [install the new constraints](docs/STORAGE.md#upgrade-and-backfill) before enabling canonical writes.

## Inserting new scalar statements together

With a batch-capable graph context, `storage.insert_scalar_batch(context, statements, vocabulary: vocabulary)` inserts 1–100 new unqualified scalar statements and returns their canonical references in input order. It verifies the visible subject links and canonical content before committing. Duplicate keys reject the whole call. Use the session's `find_or_create` for canonical reuse.

## Find statements before review

A reader can find a reported location or filter counts before any citations exist. With the [PostgreSQL example's](examples/postgresql.rb) session and refs, the same API handles both.

```ruby
place = session.query(:occurred_at).where(subject: incident).first
place&.statement&.value

counts = session.query(:injured_count).where(amount: Pglpg.gt(3))
counts.where(qualifiers: { population: population }).order(amount: :desc).limit(10).to_a
```

[Statement queries](docs/QUERIES.md) cover typed equality, quantity units, historical versions, missing values and visible result bounds.

## Refer to a statement

The [executable example](examples/reification.rb) supplies a single-viewer fixture and uses the [incident vocabulary](examples/incident.rb). Run this snippet from the repository root.

```ruby
require_relative "examples/reification"

store = IncidentExample::Statements
count = IncidentExample::Injuries
document = IncidentExample::Document

ref = store.find_or_create(count) # reuse the canonical node
occurrence = store.reify(count)   # create a distinct node each time

about_count = store.build(subject: ref, property: :described_by, value: document)
about_document = store.build(subject: document, property: :discusses, value: ref)
store.reify(about_count)
store.reify(about_document)
```

An existing statement node can appear in either position. Each level uses an ordinary node ref. None of these operations establishes truth, approves evidence or creates a direct fact edge.

Try [book authorship and page counts](examples/library.rb) or [annual revenue](examples/financial_reporting.rb) outside incident reporting. Run `bundle exec ruby examples/financial_reporting.rb` to see how amounts in different units can share an identity within a reporting period.

## Compatibility

| Component | Contract | Verification |
| --- | --- | --- |
| Ruby | 4.0 or newer | CI uses Ruby 4.0 |
| pglpg | `~> 0.5.0` | CI pins the published 0.5.0 gem |
| BigDecimal and JSON | BigDecimal 3.1+ and JSON 3.1+ | Exact values and strict JSON decoding |
| Active Record and pg | Active Record 8.1+ and pg 1.5+ via pglpg | No Rails application |
| PostgreSQL | 18 or newer for graph storage, following pglpg | CI exercises the graph adapter on PostgreSQL 18 |

The dependency ranges describe installation constraints. The [0.1.0 review](docs/RELEASE-0.1.0.md) lists the versions actually exercised. See the [public API and model](docs/API.md) and [release workflow](docs/RELEASING.md).

## Verify

```sh
export PGLPG_VERSION=0.5.0
bundle install
createdb pglpg_statements_test
createdb pglpg_statements_bench
export PGLPG_STATEMENTS_DATABASE_URL=postgresql:///pglpg_statements_test
export PGLPG_STATEMENTS_BENCH_DATABASE_URL=postgresql:///pglpg_statements_bench
bundle exec rspec --order random
bundle exec ruby examples/postgresql.rb
bundle exec ruby bench/statements.rb
bundle cache
script/check-package --local
```

Use separate test and benchmark databases. The concurrency checks and benchmark commit their own tables and remove them afterward. Without the test URL the database specs and installed PostgreSQL example are skipped.

Run the package check from a Git checkout. It verifies the actual archive against tracked files, writes the gem and SHA-256 checksum to `pkg/`, installs in a temporary consumer bundle and exercises the shipped examples. The consumer excludes the source checkout, RSpec, Rails and pglpg-knowledge. See the [changelog](CHANGELOG.md) and [MIT license](LICENSE).
