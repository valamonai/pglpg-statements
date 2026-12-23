# frozen_string_literal: true

require_relative "support/graph_fixture"

RSpec.describe Pglpg::Statements::GraphStorage, "boolean statements" do
  include_context "statement graph"

  def verified(value, **qualifiers)
    store.build(subject: incident, property: :verified, value:, qualifiers:)
  end

  it "round-trips false and selects it independently from true and both absence markers" do
    candidates = [false, true, values.unknown, values.no_value].map { |value| verified(value) }
    refs = candidates.map { |candidate| store.reify(candidate) }
    expect(refs.map { |ref| restricted.find(ref).statement }).to eql(candidates)
    expect(context.find(refs.first)).to be_label(:ScalarStatement)
    expect(context.find(refs.first)[:amount]).to be_nil
    expect(outgoing(refs.first, :SUBJECT_Incident).map { |row| row[:target].ref }).to eq([incident])

    scope = restricted.query(:verified).where(subject: incident)
    candidates.zip(refs).each do |candidate, ref|
      expect(scope.where(value: candidate.value).map(&:ref)).to eq([ref])
    end
    expect(scope.where(value: false).where(value: true)).not_to exist
  end

  it "preserves false as a scalar qualifier and filters on it alongside an entity qualifier" do
    candidate = verified(true, reviewed: false, population: population)
    ref = store.reify(candidate)
    store.reify(verified(true, reviewed: true, population: population))
    store.reify(verified(true, population: population))
    store.reify(verified(true, reviewed: false))
    expect(restricted.find(ref).statement).to eql(candidate)
    expect(outgoing(ref, :QUALIFIER).map { |row| row[:link][:position] }).to eq([1])

    scope = restricted.query(:verified).where(value: true, qualifiers: { population: population })
    expect(scope.where(qualifiers: { reviewed: false }).map(&:ref)).to eq([ref])
  end

  it "reuses the canonical false statement and distinguishes true and a changed boolean qualifier" do
    candidate = verified(false, reviewed: false)
    ref = store.find_or_create(candidate)
    expect(store.find_or_create(verified(false, reviewed: false))).to eq(ref)
    expect(store.find(ref).statement).to eql(candidate)
    refs = [ref, store.find_or_create(verified(true, reviewed: false)),
            store.find_or_create(verified(false, reviewed: true))]
    expect(refs.uniq.size).to eq(3)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(3)
  end

  it "inserts a mixed scalar batch in input order and rolls it back if a member already exists" do
    skip "requires batch inserts" unless context.respond_to?(:insert_nodes)

    storage = described_class.new
    candidates = [verified(false), count, verified(true)]
    refs = storage.insert_scalar_batch(context, candidates, vocabulary:)
    expect(refs.map { |ref| store.find(ref).statement }).to eql(candidates)

    sibling = store.build(**count.to_attributes, value: 6)
    expect { storage.insert_scalar_batch(context, [sibling, candidates.first], vocabulary:) }
      .to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(3)
    expect(store.query(:injured_count).where(value: 6)).not_to exist
    expect(refs.map { |ref| store.find(ref).statement }).to eql(candidates)
  end

  it "rolls back a boolean batch when a later subject edge cannot be inserted" do
    skip "requires batch inserts" unless context.respond_to?(:insert_nodes)

    storage = described_class.new
    candidate = verified(false)
    missing = graph.ref(:node, 99_999_999)
    invalid = store.build(**count.to_attributes, subject: missing)
    expect { storage.insert_scalar_batch(context, [candidate, invalid], vocabulary:) }
      .to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(0)
    expect(outgoing(store.find_or_create(candidate), :SUBJECT_Incident).size).to eq(1)
  end

  it "rejects a batch mixing a boolean with an entity statement before inserting either" do
    skip "requires batch inserts" unless context.respond_to?(:insert_nodes)

    expect { described_class.new.insert_scalar_batch(context, [verified(false), location], vocabulary:) }
      .to raise_error(ArgumentError)
    expect(context.match.node(:s, :Statement).count).to eq(0)
  end
end
