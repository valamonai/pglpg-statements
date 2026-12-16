# frozen_string_literal: true

require_relative "../examples/comparison"
require_relative "../examples/versions"
require_relative "../examples/reification"

RSpec.describe "Canonical statement identity" do
  let(:v) { Pglpg::Statements::Values }
  let(:registry) do
    Pglpg::Statements.define do
      property :journey do
        subject :Trip
        datatype :string
        qualifier :tag, :string
        qualifier :stop, :concept, ordered: true
        qualifier :service, :string, scope: false
      end
    end
  end
  let(:subject_ref) { Pglpg::Ref.new(:travel, :node, 1) }

  def journey(*pairs, value: "A")
    registry.build(subject: subject_ref, property: :journey, value:,
                   qualifiers: pairs.map { |k, val| registry.property_value(k, val) })
  end

  it "canonicalizes unordered groups while preserving multiplicity and the submitted order" do
    pairs = [[:tag, "b"], [:tag, "a"], [:tag, "b"]]
    first = journey(*pairs)
    second = journey(*pairs.rotate)
    fewer = journey(*pairs.uniq)
    expect(first.qualifiers.map(&:value)).to eq(%w[b a b])
    expect(registry.canonicalize(first)).to eq(registry.canonicalize(second))
    expect(registry.identity_key(first)).to eql(registry.identity_key(second))
    expect(registry.equivalent?(first, second)).to be(true)
    expect(registry.identity_key(first)).not_to eq(registry.identity_key(fewer))
    expect(registry.compare(first, fewer)).to eq(:different_scope)
    expect(first.qualifiers.map(&:value)).to eq(%w[b a b])
  end

  it "orders groups by name but keeps occurrence order within an ordered qualifier" do
    a = [:stop, Pglpg::Ref.new(:travel, :node, 2)]
    b = [:stop, Pglpg::Ref.new(:travel, :node, 3)]
    tag = [:tag, "bus"]
    expect(registry.compare(journey(a, tag, b), journey(tag, a, b))).to eq(:equivalent)
    expect(registry.compare(journey(a, b), journey(b, a))).to eq(:different_scope)
  end

  it "retains non-separator qualifiers in identity while keeping the question stable" do
    a = journey([:service, "express"])
    b = journey([:service, "limited"])
    expect(registry.identity_key(a)).not_to eq(registry.identity_key(b))
    expect(registry.scope_key(a)).to eq(registry.scope_key(b))
    expect(registry.compare(a, b)).to eq(:compatible)
  end

  it "separates typed values, arbitrary strings and repeated components" do
    statements = [journey(value: "unknown"), journey(value: v.unknown), journey(value: v.no_value),
                  journey([:tag, "a|b"]), journey([:tag, "a"], [:tag, "b"]), journey(value: "a")]
    expect(statements.map { |s| registry.identity_key(s) }.uniq.size).to eq(statements.size)
    expect(registry.compare(journey(value: "A"), journey(value: "a"))).to eq(:disjoint)
  end

  it "versions the canonical content and uses full bytes on digest collisions" do
    a = journey
    key = registry.identity_key(a)
    expect(key.version).to eq(1)
    expect(key.canonical).to eq(registry.canonicalize(a))
    expect(key.canonical).to be_frozen
    expect(key.digest).to eq(Digest::SHA256.hexdigest(key.canonical))
    expect(key.digest).to be_frozen
    allow(Digest::SHA256).to receive(:hexdigest).and_return("collision")
    b = journey(value: "B")
    expect([a, b].map { |s| registry.identity_key(s) }.uniq.size).to eq(2)
    expect(registry.equivalent?(a, b)).to be(false)
  end

  it "partitions keys by domain, graph, subject, property and definition version" do
    a = journey
    b = registry.build(**a.to_attributes, subject: Pglpg::Ref.new(:other, :node, 1))
    c = registry.build(**a.to_attributes, subject: Pglpg::Ref.new(:travel, :node, 2))
    %i[identity_key scope_key].each do |method|
      expect(registry.public_send(method, a, domain: "one")).not_to eq(registry.public_send(method, a, domain: "two"))
      expect([a, b, c].map { |s| registry.public_send(method, s) }.uniq.size).to eq(3)
    end
    expect(registry.compare(a, b)).to eq(:different_scope)
    expect(registry.compare(a, c)).to eq(:different_scope)
    expect { registry.identity_key(a, domain: "") }.to raise_error(Pglpg::Statements::ValidationError)

    editions = EditionsExample::Vocabulary
    expect(editions.compare(EditionsExample::Original, EditionsExample::Current)).to eq(:indeterminate)
    expect(editions.identity_key(EditionsExample::Original)).not_to eq(editions.identity_key(EditionsExample::Current))
  end

  it "revalidates the declared version before producing any key" do
    invalid = journey.with(definition_version: 99)
    expect { registry.identity_key(invalid) }.to raise_error(Pglpg::Statements::ValidationError)
    expect { registry.compare(journey, invalid) }.to raise_error(Pglpg::Statements::ValidationError)
  end

  it "pins the version 1 canonical digests across processes and JSON round trips" do
    vocabulary = ComparisonExample::Vocabulary
    statement = ComparisonExample::Reports.first
    codec = Pglpg::Statements::Codec
    restored = codec.load(codec.dump(statement), vocabulary:)
    expect(vocabulary.identity_key(restored)).to eq(vocabulary.identity_key(statement))
    expect(vocabulary.identity_key(restored).digest).to eq("f9f5e283f70590a0bb98cdaf43e3c2d8398d6b5c2bcd79e51f0adc1868a8d91d")
    expect(vocabulary.scope_key(restored).digest).to eq("ad05700c16eda2ef601e575a4c7dc415ebdd908c5d2419a8236601e47d96dfbb")
  end

  it "isolates definition versions even if the submitted value did not change" do
    vocabulary = Pglpg::Statements.define do
      [1, 2].each do |version|
        property :name, version: do
          subject :Trip
          datatype :string
        end
      end
    end
    current = vocabulary.build(subject: subject_ref, property: :name, value: "Sunday")
    original = vocabulary.build(**current.to_attributes, definition_version: 1)
    expect(vocabulary.compare(original, current)).to eq(:indeterminate)
    expect(vocabulary.identity_key(original)).not_to eq(vocabulary.identity_key(current))
    expect(vocabulary.scope_key(original)).not_to eq(vocabulary.scope_key(current))
  end

  it "preserves the identity of the addressed statement node" do
    vocabulary = IncidentExample::Vocabulary
    first = IncidentExample::AboutDocument
    other = vocabulary.build(**first.to_attributes, value: IncidentExample::SeparateRef)
    expect(vocabulary.identity_key(first)).not_to eq(vocabulary.identity_key(other))
    expect(vocabulary.compare(first, other)).to eq(:disjoint)
  end

  it "uses the same identity rules in the example adapter without coalescing distinct occurrences" do
    context = IncidentExample::Graph.for(viewer: :reader)
    store = IncidentExample::Vocabulary.for(context, storage: IncidentExample::ExampleStorage.new(context))
    first = IncidentExample::Injuries
    second = store.build(**first.to_attributes, value: v.quantity("+5.00"))
    expect(store.find_or_create(first)).to eq(store.find_or_create(second))
    expect(store.reify(first)).not_to eq(store.reify(second))
  end
end
