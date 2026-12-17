# Review of pglpg-statements 0.1.0

This is the first standalone package. It provides an immutable statement model, versioned vocabulary, graph storage and typed queries. Applications supply identity domains, access rules and the meaning of a proposition. Acceptance, evidence and provenance belong to consumers. There is no runtime dependency on pglpg-knowledge or Rails.

## Compatibility and adoption

- The gem declares Ruby 4.0+, pglpg `~> 0.5.0`, BigDecimal 3.1+ and JSON 3.1+. The published pglpg 0.5.0 dependency brings Active Record 8.1+ and pg 1.5+. PostgreSQL 18+ is required only for graph operations.
- The local release check used Ruby 4.0.6, pglpg 0.5.0, BigDecimal 4.1.3, JSON 3.1.0, Active Record 8.1.4.1, pg 1.7.0 and PostgreSQL 18.6 on Apple silicon. CI exercises Ruby 4.0 and PostgreSQL 18 on Linux with pglpg pinned to 0.5.0. Other combinations remain unverified.
- The [public contract](API.md) covers the builder, typed values, definition history, comparison, storage and query boundaries. Keep historical definitions available. The [value codec](VALUES.md) and [normalization algorithm](IDENTITY.md) both use version 1.
- For a new graph use `vocabulary.declare_on(self)` and the host's storage migration. For an earlier development graph, follow [upgrade and backfill](STORAGE.md#upgrade-and-backfill). The original occurrence-only schema needs `sync_constraints!` before canonical writes. The canonical schema needs no further migration.
- Choose one canonical identity authority. Graph storage uses a domain-scoped unique key and verifies full normalized content before reuse. A host with an authoritative unique row can supply its own adapter. Keep source-specific provenance and independent occurrences separate.
- Require a trusted writer for graph-backed canonical creation and reuse. Configure visibility and write policies on every generated label and structural link. Restrict direct mutation. The host retains responsibility for real tenant, project and classification policies.

## Checks for review

| Area | Verification |
| --- | --- |
| Package | Inspect the actual file manifest, version, dependency ranges and MFA metadata. Install from the archive into an isolated bundle. Run examples without Rails, RSpec or Knowledge and exercise PostgreSQL using the installed code. |
| Portability | [Library](../examples/library.rb) models both authorship and page counts. [Financial reporting](../examples/financial_reporting.rb) compares unit conversions within a reporting period and separates years. |
| Migration | Four independent nodes created with [the original graph implementation](https://github.com/valamonai/pglpg-statements/commit/1869a064a98a1a8dc6b38ac084000bfb037c7b3f) retained their refs after constraint sync. Two backfill passes produced the same two canonical refs. Both queries returned three records each. |
| Concurrency | Two connections reach insertion after both miss the lookup. Location and qualified count retries converge on one canonical node with intact links. Forced digest collisions, denied writes and outer rollback are covered. Use Read Committed for this retry behavior. |
| Visibility | Hidden nodes, structural links and qualifiers cannot consume result slots or change counts. Standalone queries use one Repeatable Read snapshot. A caller transaction supplies its own isolation level. |
| Review boundary | Verify the [changelog](../CHANGELOG.md), [query semantics](QUERIES.md) and the measurements below before following the [release procedure](RELEASING.md). |

## Measured query costs

Run `bundle exec ruby bench/statements.rb` from the repository with a dedicated `PGLPG_STATEMENTS_BENCH_DATABASE_URL`. The fixture commits 256 visible qualified counts for one incident, one location, an additional count with 64 occurrences of the same qualifier, and 32 hidden counts from a second tenant. The cutoff of three leaves 160 visible matches. A reader and an authorized importer use the tenant policy from the [PostgreSQL example](../examples/postgresql.rb).

One local client performed three warmups and 30 measured calls per operation on the environment above. Times are end-to-end milliseconds per Ruby call. The table uses nearest-rank percentiles. Graph calls count pglpg data operations. SQL events also include transaction, savepoint and timeout management, excluding schema and cached reads. Both counts show the maximum per sample.

| Operation | Median ms | P95 ms | Graph calls | SQL events |
| --- | ---: | ---: | ---: | ---: |
| Location by incident | 1.669 | 2.095 | 3 | 18 |
| Reuse an existing canonical location | 0.760 | 0.934 | 3 | 18 |
| Read all 64 qualifier positions | 1.750 | 4.365 | 3 | 18 |
| First 25 counts above three, descending | 9.798 | 15.309 | 2 | 12 |
| Exact visible count above three | 31.981 | 38.853 | 4 | 24 |

CI runs five samples per operation and checks answers and graph call ceilings on this fixture. Wall-clock timings are observations only. A full count validates every candidate in batches, so its cost grows with the number of matching rows. A page can also require additional batches when many candidates have hidden links. The benchmark covers a small warm graph with a tenant policy. Production authorization, application queues, cold caches and throughput under load remain unmeasured. These checks required no change to pglpg core.
