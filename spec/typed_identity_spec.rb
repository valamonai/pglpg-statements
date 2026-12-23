# frozen_string_literal: true

require "pglpg/statements"

RSpec.describe "Boolean values and symmetric endpoint identity" do
  let(:codec) { Pglpg::Statements::Codec }
  let(:vocabulary) do
    Pglpg::Statements.define do
      property :active do
        subject :Person
        datatype :boolean
        qualifier :checked, :boolean
      end
      property :knows do
        subject :Person
        object :Person, symmetric: true
      end
      property :manages do
        subject :Person
        object :Person
      end
    end
  end
  let(:left) { Pglpg::Ref.new(:team, :node, 2) }
  let(:right) { Pglpg::Ref.new(:team, :node, 10) }

  it "distinguishes missing, unknown, no value, booleans and strings on the wire" do
    values = Pglpg::Statements::Values
    inputs = [nil, values.unknown, values.no_value, false, true, "false", "true"]
    payloads = inputs.map { |input| codec.dump(input) }
    expect(payloads.uniq.size).to eq(inputs.size)
    expect(payloads.map { |json| codec.load(json) }).to eql(inputs)
  end

  it "rejects coerced boolean literals and malformed payloads" do
    [nil, 0, 1, "true", "false"].each do |input|
      expect { vocabulary.build(subject: left, property: :active, value: input) }
        .to raise_error(Pglpg::Statements::ValidationError)
      expect { vocabulary.property_value(:checked, input) }.to raise_error(Pglpg::Statements::ValidationError)
      json = JSON.generate(version: 1, value: { type: "boolean", value: input })
      expect { codec.load(json) }.to raise_error(Pglpg::Statements::ValidationError)
    end
  end

  it "canonicalizes only symmetric definitions before serialization and scope selection" do
    forward = vocabulary.build(subject: left, property: :knows, value: right)
    reverse = vocabulary.build(subject: right, property: :knows, value: left)
    expect(reverse.subject).to eq(left)
    expect(codec.load(codec.dump(reverse), vocabulary:)).to eql(forward)
    expect(vocabulary.scope_key(reverse)).to eql(vocabulary.scope_key(forward))
    expect(vocabulary.identity_key(reverse)).to eql(vocabulary.identity_key(forward))
    directed = vocabulary.build(subject: right, property: :manages, value: left)
    expect(directed.subject).to eq(right)
    expect(directed.value).to eq(left)
  end

  it "keeps the known subject for unknown symmetric objects and rejects cross-graph pairs" do
    pair = vocabulary.build(subject: right, property: :knows, value: Pglpg::Statements::Values.unknown)
    expect(pair.subject).to eq(right)
    expect { vocabulary.build(subject: right, property: :knows, value: left.with(graph: :other)) }
      .to raise_error(Pglpg::Statements::ValidationError) { |error| expect(error.code).to eq(:graph_mismatch) }
  end

  it "rejects incompatible endpoint labels and non-boolean symmetry options" do
    [[:City, true], [:Person, "true"]].each do |label, flag|
      expect do
        Pglpg::Statements.define do
          property :knows do
            subject :Person
            object label, symmetric: flag
          end
        end
      end.to raise_error(Pglpg::Statements::ValidationError)
    end
  end
end
