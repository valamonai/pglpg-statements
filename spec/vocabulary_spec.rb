# frozen_string_literal: true

require_relative "../examples/incident"
require_relative "../examples/library"

RSpec.describe Pglpg::Statements do
  let(:vocabulary) { IncidentExample::Vocabulary }
  let(:graph) { IncidentExample::Graph }
  let(:incident) { IncidentExample::Incident }

  it "loads against the selected public core gem without a Rails application or connection" do
    spec = Gem.loaded_specs.fetch("pglpg")
    expect(spec.version.to_s).to eq(Pglpg::VERSION)
    expect(spec.version).to satisfy { |v| Gem::Requirement.new("~> 0.6.0").satisfied_by?(v) }
    expect(spec.version.to_s).to eq(ENV["PGLPG_VERSION"]) if ENV["PGLPG_VERSION"]&.match?(/\A\d+\.\d+\.\d+\z/)
    expect(defined?(Rails)).to be_nil
    expect(ActiveRecord::Base.connected?).to be_falsey
  end

  it "keeps the definition independent of a graph or viewer" do
    graph2 = Pglpg::Graph.define(:elsewhere) { node :Incident }
    other = vocabulary.for(graph2.for(viewer: :another)).build(
      subject: graph2.ref(:node, 1), property: :injured_count, value: 5
    )
    expect(other.value).to eq(IncidentExample::Injuries.value)
    expect(other.subject).not_to eq(incident)
    expect(vocabulary).to be_frozen
    expect(vocabulary.definition_for(:occurred_at).labels.fetch(:en)).to eq("Occurred at")
    expect(ActiveRecord::Base.connected?).to be_falsey
  end

  it "uses the same statement interface for a location and an exact count" do
    location = IncidentExample::Place
    count = IncidentExample::Injuries
    expect(location).to be_a(described_class::Statement)
    expect(location.value).to eq(IncidentExample::CedarHill)
    expect(count).to be_a(described_class::Statement)
    expect(count.property).to eq(:injured_count)
    expect(count.definition_version).to eq(1)
    expect(count.value).to eq(described_class::Values.quantity(5, unit: :person))
    expect(count.main_value).to eq(described_class::PropertyValue.new(:injured_count, count.value))
    expect(count.qualifiers).to be_empty
  end

  it "keeps zero distinct from a missing value and rejects a conflicting unit" do
    attributes = { subject: incident, property: :injured_count }
    expect(vocabulary.build(**attributes, value: 0).value.amount).to eq(0)
    [nil, "5", 5.0, described_class::Values.quantity(5, unit: :page)].each do |value|
      expect { vocabulary.build(**attributes, value:) }.to raise_error(ArgumentError)
    end
  end

  it "retains repeated qualifiers and snapshots mutable inputs" do
    time = Time.utc(2026, 12, 15, 18)
    children = graph.ref(:node, 7)
    pairs = [vocabulary.property_value(:population, children),
             vocabulary.property_value(:population, children),
             vocabulary.property_value(:as_of, time)]
    count = vocabulary.build(subject: incident, property: :injured_count, value: 5, qualifiers: pairs)
    pairs.clear
    expect(count.qualifiers.map(&:value)).to eq([children, children, time])
    expect(count.qualifiers.last.value).to be_frozen
    expect(count.qualifiers.last.value).not_to equal(time)
    expect(count.qualifiers).to be_frozen
    expect(count).to be_frozen
  end

  it "supports a separate library vocabulary with its own units and qualifiers" do
    expect(LibraryExample::Length.value).to eq(described_class::Values.quantity(320, unit: :page))
    expect(LibraryExample::Credit.qualifiers.first.value).to eq("Co-author")
    expect(LibraryExample::Credit.qualifiers.first.value).to be_frozen
    expect { vocabulary.definition_for(:written_by) }.to raise_error(ArgumentError)
  end

  it "rejects ambiguous definitions" do
    expect do
      described_class.define do
        property :ambiguous do
          subject :Thing
          object :Thing
          datatype :string
        end
      end
    end.to raise_error(ArgumentError, /exactly one/)
  end

  it "rejects unknown qualifiers" do
    expect do
      vocabulary.build(subject: incident, property: :injured_count, value: 5, qualifiers: { role: "Co-author" })
    end.to raise_error(ArgumentError, /unknown qualifier/)
  end

  it "requires local node references for all graph-valued parts" do
    edge = graph.ref(:edge, 1)
    expect { vocabulary.build(subject: edge, property: :injured_count, value: 5) }.to raise_error(ArgumentError)
    [edge, LibraryExample::Book, "Cedar Hill", IncidentExample::Place].each do |value|
      expect { vocabulary.build(subject: incident, property: :occurred_at, value:) }.to raise_error(ArgumentError)
      expect do
        vocabulary.build(subject: incident, property: :injured_count, value: 5, qualifiers: { population: value })
      end.to raise_error(ArgumentError)
    end
  end
end
