# Querying statements

A reader can find a proposed value before anyone reviews or cites it. Start with a session bound to the reader's pglpg context. For a tenant-specific identity domain, use the [same domain as the writer](STORAGE.md#canonical-reuse).

```ruby
session = vocabulary.for(context, storage: :graph)

locations = session.query(:occurred_at).where(subject: incident)
locations.first&.statement&.value  # Location ref, a missing-value marker or nil
locations.where(value: cedar_hill).exists?

counts = session.query(:injured_count).where(subject: incident)
children = counts.where(qualifiers: { population: children_ref })
large = children.where(amount: Pglpg.gt(3)).order(amount: :desc)
large.count
large.limit(10).offset(10).each do |record|
  puts "#{record.ref} reports #{record.statement.value.amount} injured"
end
```

Run the [PostgreSQL example](../examples/postgresql.rb) with `PGLPG_STATEMENTS_DATABASE_URL` set to a dedicated PostgreSQL 18 database. It creates a location and a count as both independent and canonical statements, reads them as a viewer without write privileges and rolls back.

## Selecting records

`session.query(property, definition_version: nil)` selects one property, using the latest definition by default. Supply an explicit version to read historical data. Each call to `where`, `order`, `limit` or `offset` returns a new immutable query. Reuse the original to build another filter. Each execution reads fresh records.

| Filter | Meaning |
| --- | --- |
| `where(subject: incident)` | An exact node ref in the session graph. |
| `where(value: cedar_hill)` | An exact object ref. A statement ref works wherever the declaration permits one. |
| `where(value: 5)` | Typed value equality under the selected property's [normalization rules](IDENTITY.md#normalization-rules-version-1). An exact five differs from a lower bound or an estimate. This filter leaves qualifiers unconstrained. |
| `where(amount: Pglpg.gt(3))` | Compare the recorded numeric amount on a quantity. Accepts an Integer or finite BigDecimal for equality, or `Pglpg.gt`, `gte`, `lt`, `lte` or `ne` with such an argument. |
| `where(qualifiers: { population: children_ref, as_of: time })` | Each name must have at least one matching typed value. Multiple occurrences can match without repeating the statement. Repeating a filter adds another existence test. |

All filters are ANDed. For example, combine `where(amount: Pglpg.gt(3))` with `where(amount: Pglpg.lte(10))`. The query API accepts structured values only. Wrong graphs, incompatible types and undeclared properties or qualifiers fail before reading data. Use `Values.unknown` and `Values.no_value` to select the two explicit markers. A missing qualifier matches neither marker. Passing `nil` as a value is invalid.

Amount comparisons and ordering operate on the submitted amount in its original unit. Use them for a consistent unit, such as people. They do not convert mixed units. For exact value equality across configured units use `where(value: ...)`. An approximate or bounded quantity with a stated amount participates in numeric comparisons. A bare lower or upper bound has no amount. Such bounds and missing-value markers fail all amount comparisons, including `ne`. Zero is an ordinary amount.

## Ordering, pages and bounds

- By default, results follow ascending statement node ID. For quantities, `order(amount: :asc)` and `order(amount: :desc)` put absent amounts last and break ties by ascending statement ID. A later order replaces an earlier one.
- `offset(n)` skips a non-negative number of complete matching records. `limit(n)` takes 1 through `Pglpg.configuration.max_rows` records. A later limit or offset replaces the previous one. Independent reifications count separately from each other and from the canonical ref.
- `to_a` and `each` yield the same `Record` shape as `session.find(ref)`. If an unlimited result exceeds `max_rows`, materialization raises `Pglpg::TooManyRows` before yielding any partial result. Use `first` for one record or nil and `exists?` for a Boolean.
- `count` respects offset and limit. Without an explicit limit, it counts all complete matches, even above the materialization cap. Call it on the original query for an unpaged total. Counting can scan every candidate. Separate calls may observe different commits.

## Visibility and cost

The adapter uses the bound viewer's public `context.match` API. It binds the property ID and version, numeric comparisons, and eligible encoded scalar filters. A supplied ref can start the pattern. Subject takes precedence, then object, then a reference qualifier with its name. Remaining typed conditions are checked during reconstruction. No query accepts raw SQL. There is no dependency on a citation, assertion, review status or knowledge-layer table.

The primary pattern and additional link patterns use the same ordering. Each reads batches of up to 128 rows, capped by the configured `max_rows`. The adapter joins visible links by statement ref and preserves distinct edge positions across batches. It validates all required links, including qualifiers outside the requested filter, before counting or applying the result window. A hidden, incomplete, inconsistent or out-of-domain record consumes no result slot. Even a single requested result can require several batches. The pglpg statement timeout applies to each database read. There is no fixed ceiling on total candidates scanned.

Each standalone execution uses a Repeatable Read transaction so that all batches see one PostgreSQL snapshot. Inside an existing application transaction the adapter uses the caller's isolation level. Choose Repeatable Read or stronger on the outer transaction when a stable snapshot across batches or several calls is required. The host is responsible for protecting the stored statement and its links with appropriate policies, as described in [storage](STORAGE.md#transactions-and-access).
