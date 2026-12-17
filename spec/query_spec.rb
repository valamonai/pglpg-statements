# frozen_string_literal: true

require_relative "support/graph_fixture"

RSpec.describe Pglpg::Statements::Query do
  include_context "statement graph"

  let(:locations) { restricted.query(:occurred_at) }
  let(:counts) { restricted.query(:injured_count) }

  def injuries(number, **qualifiers)
    store.build(subject: incident, property: :injured_count, value: number, qualifiers:)
  end

  it "finds an uncited location by its incident, object, or both" do
    ref = store.reify(location)
    elsewhere = context.insert_node(:City)
    store.reify(store.build(**location.to_attributes, subject: context.insert_node(:Incident), value: elsewhere))
    expect(locations.where(subject: incident).to_a).to eq([restricted.find(ref)])
    expect(locations.where(value: city).map(&:ref)).to eq([ref])
    expect(locations.where(value: city).where(subject: incident).first.ref).to eq(ref)
    expect(locations.where(value: elsewhere, subject: incident)).not_to exist
    expect(locations.count).to eq(2)
  end

  it "composes typed comparisons, subject and population without requiring citations" do
    low = store.reify(injuries(3, population: population))
    high = store.find_or_create(injuries(5, population: population))
    other = store.reify(injuries(7))
    scope = counts.where(subject: incident).where(amount: Pglpg.gt(3)).order(amount: :desc)
    expect(scope.map(&:ref)).to eq([other, high])
    expect(scope.where(amount: Pglpg.lte(5)).map(&:ref)).to eq([high])
    expect(scope.where(qualifiers: { population: population }).first.ref).to eq(high)
    expect(counts.where(qualifiers: { population: population }).map(&:ref)).to eq([low, high])
    expect(counts.map(&:ref)).to eq([low, high, other])
  end

  def result_summary(scope)
    [scope.map(&:ref), scope.count, scope.exists?, scope.first&.ref,
     scope.limit(1).map(&:ref), scope.offset(1).limit(1).map(&:ref), scope.offset(1).limit(1).count]
  end

  def hide_link(ref, type)
    context.update_edge(outgoing(ref, type).first[:link].ref, attrs: { classification: 3 })
  end

  it "paginates only complete statements even when hidden rows sort first and span several batches" do
    first = store.reify(injuries(7, population: population))
    second = store.reify(injuries(4, population: population))
    scope = counts.order(amount: :desc)
    by_population = scope.where(qualifiers: { population: population })
    before = result_summary(scope)
    expect(before).to eq([[first, second], 2, true, first, [first], [second], 1])

    secret = { classification: 3 }
    hidden_subject = context.insert_node(:Incident, attrs: secret)
    hidden_population = context.insert_node(:Concept, attrs: secret)
    context.update_node(store.reify(injuries(100, population: population)), attrs: secret)
    store.reify(store.build(**injuries(90, population: population).to_attributes, subject: hidden_subject))
    hide_link(store.reify(injuries(80, population: population)), :SUBJECT_Incident)
    hide_link(store.reify(injuries(70, population: population)), :QUALIFIER)
    pairs = [population, hidden_population].map { |ref| vocabulary.property_value(:population, ref) }
    store.reify(store.build(**injuries(60).to_attributes, qualifiers: pairs))
    # One visible matching link cannot compensate for a second, invisible slot.
    dupes = [pairs.first, pairs.first]
    hide_link(store.reify(store.build(**injuries(50).to_attributes, qualifiers: dupes)), :QUALIFIER)

    allow(Pglpg.configuration).to receive(:max_rows).and_return(2)
    expect(result_summary(scope)).to eq(before)
    expect(result_summary(by_population)).to eq(before)
    expect(result_summary(scope.where(subject: incident))).to eq(before)
    expect(counts.where(qualifiers: { population: hidden_population })).not_to exist
    expect(store.query(:injured_count).count).to eq(8)
    expect(store.query(:injured_count).limit(2).count).to eq(2)
    expect { store.query(:injured_count).to_a }.to raise_error(Pglpg::TooManyRows)
  end

  it "ignores hidden objects and relationship edges in discovery, counts and pagination" do
    secret = context.insert_node(:City, attrs: { classification: 3 })
    store.reify(store.build(**location.to_attributes, value: secret))
    hide_link(store.reify(location), :OBJECT_Location)
    hide_link(store.reify(location), :SUBJECT_Incident)
    visible = store.reify(location)
    allow(Pglpg.configuration).to receive(:max_rows).and_return(1)
    [locations, locations.where(subject: incident), locations.where(value: city)].each do |scope|
      expect(result_summary(scope)).to eq([[visible], 1, true, visible, [visible], [], 0])
    end
    expect(result_summary(locations.where(value: secret))).to eq(
      result_summary(locations.where(value: graph.ref(:node, 999_999)))
    )
  end

  it "deduplicates statement refs and preserves repeated qualifier edges across page boundaries" do
    pair = vocabulary.property_value(:population, population)
    other = vocabulary.property_value(:population, context.insert_node(:Concept))
    original = store.build(**count.to_attributes, qualifiers: [pair, other, pair])
    refs = [store.reify(original), store.find_or_create(original)]
    allow(Pglpg.configuration).to receive(:max_rows).and_return(2)
    scope = counts.where(qualifiers: { population: population })
    expect(scope.map(&:ref)).to eq(refs)
    expect(scope.count).to eq(2)
    expect(scope.first.statement.qualifiers).to eq([pair, other, pair])
    expect(scope.where(qualifiers: { population: other.value }).offset(1).first.ref).to eq(refs.last)
  end

  it "recognizes unknown, explicit absence, bounded values and zero independently" do
    refs = [values.unknown, values.no_value, values.quantity(min: 4), 0, values.quantity("+5.00")].map do |n|
      store.reify(injuries(n))
    end
    expect(counts.where(value: values.unknown).first.ref).to eq(refs[0])
    expect(counts.where(value: values.no_value).first.ref).to eq(refs[1])
    expect(counts.where(value: values.quantity(min: 4)).first.ref).to eq(refs[2])
    expect(counts.where(amount: 0).first.ref).to eq(refs[3])
    expect(counts.where(value: 5).first.ref).to eq(refs[4])
    expect(counts.where(amount: Pglpg.gt(3)).map(&:ref)).to eq([refs.last])
    expect(counts.order(amount: :asc).map(&:ref)).to eq([refs[3], refs[4], *refs.first(3)])
    expect(counts.order(amount: :desc).map(&:ref)).to eq([refs[4], refs[3], *refs.first(3)])
    expect(counts.where(qualifiers: { population: values.no_value })).not_to exist
  end

  it "distinguishes normalized value equality from recorded amounts in the source unit" do
    km = values.quantity(1, unit: :km)
    ref = store.reify(store.build(subject: incident, property: :distance, value: km))
    exact = store.reify(store.build(subject: incident, property: :distance, value: 1000))
    estimate = values.quantity(1000, approximate: true)
    approximate = store.reify(store.build(subject: incident, property: :distance, value: estimate))
    distances = restricted.query(:distance)
    expect(distances.where(value: 1000).map(&:ref)).to eq([ref, exact])
    expect(distances.where(amount: 1000).map(&:ref)).to eq([exact, approximate])
  end

  it "keeps marker values on an object property and pins a single version per query" do
    missing = store.reify(store.build(**location.to_attributes, value: values.no_value))
    actual = store.reify(location)
    expect(locations.map(&:ref)).to eq([missing, actual])
    expect(locations.where(value: values.no_value).map(&:ref)).to eq([missing])
    old = store.reify(store.build(subject: incident, property: :category, value: population, definition_version: 1))
    current = store.reify(store.build(subject: document, property: :category, value: city))
    expect(restricted.query(:category).map(&:ref)).to eq([current])
    expect(restricted.query(:category, definition_version: 1).where(value: population).map(&:ref)).to eq([old])
  end

  it "selects exact scalar values and qualifiers, snapshots inputs and binds text as data" do
    text = +"A witness's account, $1 – تهران"
    moment = Time.utc(2026, 1, 1)
    target = store.reify(injuries(6, note: text, as_of: moment))
    note = store.reify(store.build(subject: target, property: :annotation, value: text))
    store.reify(injuries(6, note: "other", as_of: moment))
    filtered = counts.where(qualifiers: { as_of: moment, note: text })
    annotations = restricted.query(:annotation).where(value: text)
    text.replace("other")
    expect(filtered.map(&:ref)).to eq([target])
    expect(annotations.map(&:ref)).to eq([note])
    expect(restricted.query(:annotation).where(value: text)).not_to exist
  end

  it "does not cross canonical domains and still includes independent occurrences" do
    session = vocabulary.for(context, storage: Pglpg::Statements::GraphStorage.new(domain: :alpha))
    one = store.find_or_create(count)
    two = session.find_or_create(count)
    independent = store.reify(count)
    expect(counts.map(&:ref)).to eq([one, independent])
    expect(session.query(:injured_count).map(&:ref)).to eq([two, independent])
  end

  it "rejects ambiguous endpoints and broken projections even when the requested link matches" do
    ref = store.reify(location)
    context.insert_edge(:OBJECT_Location, from: ref, to: context.insert_node(:City))
    second = store.reify(location)
    context.insert_edge(:SUBJECT_Incident, from: second, to: context.insert_node(:Incident))
    context.update_node(store.reify(count), properties: { amount: 100 })
    expect(locations.count).to eq(0)
    expect(locations.where(value: city)).not_to exist
    expect(locations.where(subject: incident)).not_to exist
    expect(counts.where(amount: Pglpg.gt(3))).not_to exist
  end

  it "enforces the output bound after visibility and applies the offset to complete results" do
    refs = 3.times.map { store.reify(count) }
    allow(Pglpg.configuration).to receive(:max_rows).and_return(2)
    expect(counts.count).to eq(3)
    expect(counts.limit(2).map(&:ref)).to eq(refs.take(2))
    expect(counts.offset(1).map(&:ref)).to eq(refs.drop(1))
    expect(counts.offset(3).first).to be_nil
    expect { counts.to_a }.to raise_error(Pglpg::TooManyRows)
    expect { counts.limit(3) }.to raise_error(ArgumentError)
  end

  it "uses a bounded number of MATCH reads per batch and no point lookups" do
    12.times { |i| store.reify(injuries(i, population: population)) }
    reads = []
    subscriber = lambda do |*args|
      payload = args.last
      reads << payload if payload[:name] == "Pglpg"
    end
    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      expect(counts.where(amount: Pglpg.gt(3)).to_a.size).to eq(8)
    end
    expect(reads.size).to eq(2)
    expect(reads.first[:binds].map(&:value)).to include("3.0")
  end

  it "reads the graph in one snapshot and refreshes on the next call", :concurrent do
    ref = store.reify(injuries(5, population: population))
    link = outgoing(ref, :QUALIFIER).first[:link].ref
    writer = context
    changed = false
    subscriber = lambda do |*args|
      next if changed || args.last[:name] != "Pglpg"

      changed = true
      Thread.new do
        GraphFixture::Database.connection_pool.with_connection do
          writer.update_edge(link, attrs: { classification: 3 })
        end
      end.value
    end

    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      expect(counts.first.ref).to eq(ref)
    end
    expect(changed).to be(true)
    expect(counts.first).to be_nil
    expect(counts.count).to eq(0)
    expect(store.query(:injured_count).first.ref).to eq(ref)
  end

  it "checks vocabulary, graph, types and pagination before execution" do
    foreign = Pglpg::Ref.new(:another_graph, :node, 1)
    expect { vocabulary.for(context).query(:occurred_at) }.to raise_error(Pglpg::Statements::StorageRequired)
    expect { restricted.query(:unknown) }.to raise_error(Pglpg::Statements::ValidationError)
    expect { restricted.query(:category, definition_version: 3) }.to raise_error(Pglpg::Statements::ValidationError)
    expect { locations.where(subject: foreign) }.to raise_error(ArgumentError)
    expect { locations.where(value: foreign) }.to raise_error(ArgumentError)
    expect { locations.where(qualifiers: { other: 1 }) }.to raise_error(ArgumentError)
    expect { counts.where(qualifiers: { population: foreign }) }.to raise_error(ArgumentError)
    expect { counts.where(value: -1) }.to raise_error(ArgumentError)
    expect { counts.where(value: nil) }.to raise_error(ArgumentError)
    expect { counts.where(amount: nil) }.to raise_error(ArgumentError)
    expect { counts.where(amount: Pglpg.gt("3")) }.to raise_error(ArgumentError)
    expect { locations.where(amount: 3) }.to raise_error(ArgumentError)
    expect { locations.order(amount: :desc) }.to raise_error(ArgumentError)
    expect { counts.order(amount: :invalid) }.to raise_error(ArgumentError)
    expect { counts.offset(-1) }.to raise_error(ArgumentError)
    expect { counts.limit(0) }.to raise_error(ArgumentError)
  end
end
