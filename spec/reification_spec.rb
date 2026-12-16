# frozen_string_literal: true

require_relative "../examples/reification"

RSpec.describe "Statement reification" do
  let(:vocabulary) { IncidentExample::Vocabulary }
  let(:context) { IncidentExample::Graph.for(viewer: :reviewer) }
  let(:storage) { IncidentExample::ExampleStorage.new(context) }
  let(:session) { vocabulary.for(context, storage:) }
  let(:count) { IncidentExample::Injuries }
  let(:document) { IncidentExample::Document }

  it "keeps distinct occurrences separate from canonical lookup for either value kind" do
    [count, IncidentExample::Place].each do |statement|
      first = session.reify(statement)
      second = session.reify(statement)
      canonical = session.find_or_create(statement)
      expect([first, second, canonical].uniq.size).to eq(3)
      expect(session.find_or_create(statement)).to eq(canonical)
      expect(canonical).to be_a(Pglpg::Ref)
      expect(canonical).to be_node
    end
  end

  it "allows each kind of statement ref in either position, including subsequent levels" do
    [session.reify(count), session.find_or_create(IncidentExample::Place)].each do |ref|
      subject = session.build(subject: ref, property: :described_by, value: document)
      object = session.build(subject: document, property: :discusses, value: ref)
      expect(subject.subject).to eq(object.value)
      about = session.reify(subject)
      expect(session.find_or_create(object)).not_to eq(about)
      nested = session.build(subject: document, property: :discusses, value: about)
      expect(session.reify(nested)).to be_node
    end
  end

  it "distinguishes two reifications in subsequent statements" do
    refs = 2.times.map { session.reify(count) }
    statements = refs.map { |ref| session.build(subject: document, property: :discusses, value: ref) }
    expect(statements.map { |s| session.find_or_create(s) }.uniq.size).to eq(2)
  end

  it "checks the referenced label at the storage boundary" do
    wrong = session.build(subject: document, property: :discusses, value: IncidentExample::Incident)
    expect { session.reify(wrong) }.to raise_error(Pglpg::Statements::ValidationError, /invalid object/) do |error|
      expect(error.path).to eq([:value])
    end
    wrong = session.build(subject: IncidentExample::CedarHill, property: :described_by, value: document)
    expect { session.find_or_create(wrong) }.to raise_error(Pglpg::Statements::ValidationError, /invalid subject/) do |error|
      expect(error.path).to eq([:subject])
    end
  end

  it "passes the bound viewer through on every call, including canonical hits" do
    session.find_or_create(count)
    other = vocabulary.for(context.graph.for(viewer: :other), storage:)
    expect { other.find_or_create(count) }.to raise_error(ArgumentError, /viewer/)
    expect { other.reify(count) }.to raise_error(ArgumentError, /viewer/)
  end

  it "prevents cross-graph writes and mismatched definitions before calling storage" do
    wrong = vocabulary.build(subject: LibraryExample::Book, property: :injured_count, value: 5)
    expect(storage).not_to receive(:reify)
    expect { session.reify(wrong) }.to raise_error(ArgumentError, /bound graph/)
    expect { session.reify(count.with(definition_version: 2)) }.to raise_error(ArgumentError, /vocabulary/)
  end

  it "rejects invalid refs returned by the adapter" do
    [nil, context.graph.ref(:edge, 1), LibraryExample::Book].each do |ref|
      allow(storage).to receive(:reify).and_return(ref)
      expect { session.reify(count) }.to raise_error(ArgumentError, /bound graph/)
    end
  end

  it "never silently falls back to a process-local store" do
    bound = vocabulary.for(context)
    expect { bound.reify(count) }.to raise_error(Pglpg::Statements::StorageRequired)
    expect { bound.find_or_create(count) }.to raise_error(Pglpg::Statements::StorageRequired)
  end
end
