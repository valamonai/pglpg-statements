# Typed values and JSON

Use `Pglpg::Statements::Values` to construct immutable values. The same rules apply to a statement's main value and its qualifiers. The [executable example](../examples/uncertainty.rb) works without a database.

## Missing information

| Source | Representation |
| --- | --- |
| No information about injuries | Omit the statement. The codec accepts top-level `nil` for a missing entry. |
| People were injured, count unspecified | `Values.unknown` |
| The source explicitly states the property has no value | `Values.no_value` |
| Nobody was injured | `Values.quantity(0, unit: :person)` |

The builder rejects `nil`. Explicit unknown and no-value markers also work for node-valued properties. A subject must always be a node ref.

## Quantities

```ruby
require "pglpg/statements"

v = Pglpg::Statements::Values
v.quantity("1.2300", unit: :km)
v.quantity(min: 5, unit: :person)
v.quantity(max: "2.5", unit: :km)
v.quantity(min: 3, max: 10)
v.quantity(5, min: 3, max: 10, approximate: true)
```

- The amount, lower bound and upper bound are independent. At least one must be present. Bounds are inclusive and ordered. Any nominal amount must lie within them. An estimate flag records an explicit approximation without inventing bounds or a midpoint.
- Read the numbers through `amount`, `min` and `max`. They return an Integer, a BigDecimal or `nil`. Use `amount_literal`, `min_literal` and `max_literal` for the original decimal text. `approximate?` returns a boolean.
- Pass an Integer, finite BigDecimal or plain signed decimal string to the factory. Supply strings to retain trailing zeros and signs. BigDecimal cannot recover formatting lost before construction. The builder accepts an Integer or BigDecimal directly. Wrap decimal strings with `Values.quantity`. Binary floats, exponent strings, grouping separators and nonfinite values are rejected for quantities.
- A declared unit fills an omitted unit. The builder rejects conflicting units unless the property declares an [exact conversion factor](IDENTITY.md). The statement keeps the source unit. Decimal scale alone determines neither measurement uncertainty nor an interval.
- Use `datatype :quantity, integer: true, minimum: 0` for nonnegative counts. Each supplied number, including each bound, must satisfy the restrictions. The integer flag tests numerical integrality. The optional minimum is an Integer in the declared unit. Absent bounds stay absent.

## Dates and coordinates

```ruby
require "pglpg/statements"

v = Pglpg::Statements::Values
month = v.date("2026-03", precision: :month)
day = v.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day,
             gregorian: Date.new(2026, 3, 21))
point = v.coordinates("35.68920", "51.3890", precision: "0.001", globe: :earth)
```

`CalendarDate` keeps `literal`, `calendar`, `precision` and an optional host-supplied `gregorian` day. The default calendar is Gregorian. Source precision can be `:year`, `:month`, `:day` or `nil` for unknown. Gregorian literals use YYYY, YYYY-MM or YYYY-MM-DD. The literal must contain at least the declared precision. The host validates other calendar systems and supplies a corresponding Gregorian Date when available.

`to_date` returns a day only for day-level Gregorian input or a host-mapped day. Partial dates, missing precision and unmapped calendars raise `ValidationError` with code `:unsupported_conversion`. The gem preserves the original source digits. The codec writes the mapped day in the proleptic Gregorian calendar, preserving the absolute day even when Ruby uses a historical calendar reform date. It does no Jalali arithmetic.

Coordinates use degrees. Latitude ranges from −90 to 90, longitude from −180 to 180. The globe defaults to `:earth`. A supplied precision must be positive and is expressed in degrees. An omitted precision stays unknown. Decimal strings retain their spelling through `latitude_literal`, `longitude_literal` and `precision_literal`. Coordinates also accept finite floats using their Ruby decimal spelling.

## Versioned JSON

```ruby
require_relative "../examples/uncertainty"

codec = Pglpg::Statements::Codec
json = codec.dump(UncertaintyExample::AtLeastFive)
statement = codec.load(json, vocabulary: IncidentExample::Vocabulary)
statement.value.min    # => 5
statement.value.amount # => nil
```

Version 1 uses an envelope with `version` and `value` fields. The latter contains a tagged object or a top-level null. The tag distinguishes literal strings from typed values. Node IDs and quantity numerals travel as strings to avoid JSON numeric rounding. Ruby Date retains its calendar reform setting. Ruby Time retains its exact instant, numeric offset in whole seconds and UTC flag. Named time zone rules are outside the format.

`Codec.load` accepts a standalone value without a vocabulary. Loading a statement requires its vocabulary and revalidates the subject, graph, property version, main value and ordered qualifier pairs. Decoding a ref performs no authorization or graph lookups. The adapter still checks visibility and labels on use. Unknown versions, malformed fields, duplicate keys and unrecognized tags fail explicitly. The encoding preserves presentation details and should not be used as a semantic identity key.

## Wikibase mapping limits

The [Wikibase JSON format](https://doc.wikimedia.org/Wikibase/master/php/docs_topics_json.html) describes the corresponding snak and value representations.

- Unknown and explicit absence correspond conceptually to `somevalue` and `novalue`. A missing statement produces neither.
- A Wikibase quantity needs a nominal amount and either both interval endpoints or neither. A one-sided bound or a range without a nominal amount needs an application-specific representation. An approximation flag alone supplies no numeric interval.
- Applications must map local node IDs, units, calendars and globes to the target identifiers. Preserving a Jalali literal or a Gregorian equivalent does not establish a Wikibase calendar mapping. Export requires an explicit precision policy when precision is unknown.
- The codec implements the gem's JSON format. It provides no automatic Wikibase conversion or RDF serialization.
