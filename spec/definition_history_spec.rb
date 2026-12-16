# frozen_string_literal: true

require_relative "../examples/versions"
require_relative "../examples/incident"

RSpec.describe "Versioned property definitions" do
  let(:vocabulary) { EditionsExample::Vocabulary }
  let(:graph) { Pglpg::Graph.define(:books) { node :Book } }
  let(:book) { graph.ref(:node, 1) }
  let(:old) { EditionsExample::Original }

  it "selects the highest version even if declarations are out of order" do
    registry = Pglpg::Statements.define do
      [3, 1, 2].each do |number|
        property :title, version: number do
          subject :Book
          datatype :string
        end
      end
    end
    expect(registry.versions_for(:title)).to eq([1, 2, 3])
    expect(registry.definition_for(:title).version).to eq(3)
    expect(registry.build(subject: book, property: :title, value: "Example").definition_version).to eq(3)
  end

  it "exposes a stable ID and localized metadata for each definition" do
    expect(vocabulary.versions_for(:extent)).to eq([1, 2])
    definition = vocabulary.definition_for(:extent)
    expect(definition).to be_a(Pglpg::Statements::PropertyDefinition)
    expect(definition.id).to eq(:extent)
    expect(definition.version).to eq(2)
    expect(definition.unit).to eq(:page)
    expect(definition.labels.fetch(:fr)).to eq("Pages")
    expect(definition.descriptions.fetch(:en)).to eq("Pages in this edition")
    expect(definition.aliases.fetch(:en)).to eq(["Page count", "Length"])
    expect(vocabulary.definition_for(:extent, version: 1).datatype).to eq(:string)
    expect(vocabulary.build(subject: book, property: :extent, value: 524).definition_version).to eq(2)
  end

  it "round-trips typed values, refs, repetitions and historical definitions without a connection" do
    expect(ActiveRecord::Base).not_to receive(:establish_connection)
    expect(Pglpg::Context).not_to receive(:new)
    pair = vocabulary.property_value(:edition, Date.new(2026, 1, 1))
    current = vocabulary.build(subject: book, property: :extent, value: 524, qualifiers: [pair, pair])
    expect(EditionsExample::Restored).to eql(old)
    [old, current, EditionsExample::Current].each do |statement|
      expect(vocabulary.build(**statement.to_attributes)).to eql(statement)
    end
    expect(current.qualifiers).to eq([pair, pair])
    expect(old.qualifiers.first.value).to eq("First")
    expect(IncidentExample::Vocabulary.build(**IncidentExample::Place.to_attributes)).to eql(IncidentExample::Place)
  end

  it "constructs repeated qualifiers against an exact historical definition" do
    definition = vocabulary.definition_for(:extent, version: 1)
    pair = definition.qualifier_value(:edition, "First")
    expect(pair).to eq(old.qualifiers.first)
    expect(vocabulary.build(**old.to_attributes, qualifiers: [pair, pair]).qualifiers).to eq([pair, pair])
  end

  it "passes the historical definition to both writes" do
    context = graph.for(viewer: :reader)
    storage = double("storage")
    session = vocabulary.for(context, storage:)
    definition = vocabulary.definition_for(:extent, version: 1)
    %i[reify find_or_create].each do |operation|
      expect(storage).to receive(operation).with(context, old, definition:).and_return(graph.ref(:node, 2))
      session.public_send(operation, old)
    end
  end

  it "does not allow missing history to fall back to the latest version" do
    [0, 3, nil, "1"].each do |version|
      expect { vocabulary.build(**old.to_attributes, definition_version: version) }
        .to raise_error(Pglpg::Statements::ValidationError) { |error|
          expect(error.code).to eq(:unknown_version)
          expect(error.path).to eq([:definition_version])
        }
    end
  end

  it "keeps property IDs, statement equality and hash keys stable across translations" do
    translated = Pglpg::Statements.define do
      property :extent, version: 1 do
        subject :Book
        datatype :string
        qualifier :edition, :string
        label de: "Umfang"
        aliases de: ["Länge"]
      end
    end
    rebuilt = translated.build(**old.to_attributes)
    expect(translated.definition_for(:extent).id).to eq(:extent)
    expect({ old => "unchanged" }.fetch(rebuilt)).to eq("unchanged")
  end

  it "copies mutable metadata and freezes all nested collections" do
    name = +"Length"
    words = [name]
    registry = Pglpg::Statements.define do
      property :length do
        subject :Book
        datatype :quantity
        label en: name
        description en: name
        aliases en: words
      end
    end
    name.replace("Modified")
    words.clear
    definition = registry.definition_for(:length)
    expect(definition.labels[:en]).to eq("Length")
    expect(definition.descriptions[:en]).to eq("Length")
    expect(definition.aliases[:en]).to eq(["Length"])
    expect { definition.aliases[:en].first << "!" }.to raise_error(FrozenError)
    expect { definition.aliases[:en] << "Other" }.to raise_error(FrozenError)
    expect { definition.labels[:en] = "Other" }.to raise_error(FrozenError)
    expect { definition.qualifiers[:edition] = :string }.to raise_error(FrozenError)
  end

  it "copies direct PropertyValue inputs and Statement qualifier arrays, including with" do
    text = +"First"
    pair = Pglpg::Statements::PropertyValue.new(:edition, text)
    pairs = [pair]
    copy = old.with(qualifiers: pairs)
    text.replace("Second")
    pairs.clear
    expect(copy).to eql(old)
    expect(copy.qualifiers).to be_frozen
    expect(pair.value).to be_frozen
    expect { copy.qualifiers << pair }.to raise_error(FrozenError)
  end
end
