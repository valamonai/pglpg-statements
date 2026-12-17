# frozen_string_literal: true

require_relative "../examples/uncertainty"
require_relative "../examples/versions"

RSpec.describe Pglpg::Statements::Codec do
  let(:values) { Pglpg::Statements::Values }
  let(:vocabulary) { IncidentExample::Vocabulary }

  def round_trip(value, **options)
    encoded = described_class.dump(value)
    decoded = described_class.load(encoded, **options)
    expect(decoded).to eql(value)
    expect(described_class.dump(decoded)).to eq(encoded)
    decoded
  end

  it "preserves the absolute day of historical calendar mappings across reform dates" do
    [Date::ITALY, Date::JULIAN, Date::GREGORIAN].each do |start|
      day = Date.new(1500, 3, 1, start)
      mapped = values.date("source day", calendar: :historical, precision: :day, gregorian: day)
      expect(round_trip(mapped).to_date.jd).to eq(day.jd)
    end
  end

  def invalid(code)
    raise_error(Pglpg::Statements::ValidationError) { |error| expect(error.code).to eq(code) }
  end

  it "distinguishes a missing statement, explicit no value, unknown and zero in JSON" do
    inputs = [nil, values.no_value, values.unknown, values.quantity(0)]
    expect(inputs.map { |value| round_trip(value) }.uniq.size).to eq(4)
    expect(inputs.map { |value| described_class.dump(value) }.uniq.size).to eq(4)
  end

  it "does not confuse explicit absence with missing data on a relationship" do
    [values.unknown, values.no_value].each do |value|
      statement = vocabulary.build(**IncidentExample::Place.to_attributes, value:)
      expect(round_trip(statement, vocabulary:).value).to equal(value)
    end
  end

  it "round-trips all supported value shapes, preserving the original literal where available" do
    inputs = [
      "خبر", Pglpg::Ref.new(:places, :node, 9_007_199_254_740_993),
      values.quantity("+5.0000", unit: :km), values.quantity(min: 1), values.quantity(max: "3.50"),
      values.quantity(min: -1, max: 5), values.quantity(3, min: 2, max: 7, approximate: true),
      values.coordinates("35.68920", "51.3890", precision: "0.0010", globe: :earth),
      values.date("2026", precision: :year), values.date("2026-05", precision: :month),
      values.date("2026-05-01"), values.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day),
      UncertaintyExample::ReportedDay, Date.new(2026, 1, 1), Date.new(1500, 2, 3, Date::JULIAN),
      Time.at(Rational(-1, 3)).getlocal("+03:30"), Time.utc(2026, 12, 16)
    ]
    inputs.each { |value| expect(round_trip(value)).to be_frozen }
  end

  it "round-trips both kinds of statement with the exact property definition" do
    [IncidentExample::Place, IncidentExample::Injuries, UncertaintyExample::AtLeastFive].each do |statement|
      round_trip(statement, vocabulary:)
    end
    round_trip(EditionsExample::Original, vocabulary: EditionsExample::Vocabulary)
    round_trip(EditionsExample::Current, vocabulary: EditionsExample::Vocabulary)
  end

  it "preserves repeated qualifiers, their order, uncertainty and source calendars" do
    registry = Pglpg::Statements.define do
      property :position do
        subject :Observation
        datatype :coordinates
        qualifier :date, :date
        qualifier :accuracy, :quantity
      end
    end
    day = registry.property_value(:date, UncertaintyExample::ReportedDay)
    accuracy = registry.property_value(:accuracy, values.quantity(max: "2.00", unit: :km))
    statement = registry.build(subject: Pglpg::Ref.new(:survey, :node, 1), property: :position,
                               value: values.coordinates(0, 0), qualifiers: [day, accuracy, day])
    round_trip(statement, vocabulary: registry)
  end

  it "validates the decoded value against the historical vocabulary and graph" do
    json = described_class.dump(IncidentExample::Place)
    expect { described_class.load(json) }.to invalid(:missing_vocabulary)
    data = JSON.parse(json)
    data["value"]["definition_version"] = 7
    expect { described_class.load(JSON.generate(data), vocabulary:) }.to invalid(:unknown_version)
    data["value"]["definition_version"] = 1
    data["value"]["value"]["graph"] = "elsewhere"
    expect { described_class.load(JSON.generate(data), vocabulary:) }.to invalid(:graph_mismatch)
  end

  it "rejects unknown tags, versions, malformed fields, silent coercion and edges" do
    expect { described_class.dump(Pglpg::Ref.new(:graph, :edge, 1)) }.to invalid(:invalid_ref)
    expect { described_class.load('{"version":2,"value":null}') }.to invalid(:unsupported_version)
    [nil, "", "null", "[]", "{}", '{"version":1,"value":null,"value":null}',
     '{"version":1,"value":{"type":"unrecognized"}}',
     '{"version":1,"value":{"type":"unknown","amount":"5"}}',
     '{"version":1,"value":{"type":"coordinates"}}',
     '{"version":1,"value":{"type":"node","graph":"g","id":2}}'].each do |bad|
      expect { described_class.load(bad) }.to invalid(:invalid_encoding)
    end
  end
end
