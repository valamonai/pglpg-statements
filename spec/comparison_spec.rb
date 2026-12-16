# frozen_string_literal: true

require_relative "../examples/comparison"

RSpec.describe "Statement comparison" do
  let(:values) { Pglpg::Statements::Values }
  let(:vocabulary) { ComparisonExample::Vocabulary }
  let(:reports) { ComparisonExample::Reports }
  let(:other) do
    Pglpg::Statements.define do
      property :measurement do
        subject :Incident
        datatype :quantity
      end
      property :window do
        subject :Incident
        datatype :string
        qualifier :from, :date, scope: :required
        qualifier :until, :date, scope: :required
      end
      property :day do
        subject :Incident
        datatype :date
      end
      property :position do
        subject :Incident
        datatype :coordinates
      end
    end
  end

  def count(value) = ComparisonExample.count(value)

  def distance(value)
    vocabulary.build(subject: ComparisonExample::Incident, property: :distance, value:)
  end

  def build(property, value, qualifiers = {})
    other.build(subject: ComparisonExample::Incident, property:, value:, qualifiers:)
  end

  it "reproduces the five-report fixture without making a review decision" do
    expect(reports.map { |s| vocabulary.identity_key(s) }.uniq.size).to eq(4)
    groups = reports.uniq { |s| vocabulary.identity_key(s) }.group_by { |s| vocabulary.scope_key(s) }
    expect(groups.size).to eq(3)
    expect(groups.values.map(&:size).sort).to eq([1, 1, 2])
    expect(vocabulary.compare(reports[0], reports[1])).to eq(:equivalent)
    expect(vocabulary.compare(reports[0], reports[2])).to eq(:different_scope)
    expect(vocabulary.compare(reports[0], reports[3])).to eq(:different_scope)
    expect(vocabulary.compare(reports[0], reports[4])).to eq(:disjoint)
  end

  it "keeps unqualified scope distinct from an incomplete required scope" do
    expect(vocabulary.scope_key(distance(1))).to be_a(Pglpg::Statements::IdentityKey)
    expect(vocabulary.scope_key(distance(1))).to eq(vocabulary.scope_key(distance(2)))
    expect(vocabulary.compare(distance(1), reports.first)).to eq(:different_scope)

    window = build(:window, "open", from: values.date("2026-01-01"), until: Date.new(2026, 1, 31))
    expect(other.scope_key(window)).to be_nil
    expect(other.compare(window, window)).to eq(:indeterminate)
  end

  it "returns indeterminate for missing or unknown scope instead of using a wildcard" do
    [[], { population: ComparisonExample::Everyone },
     { population: values.unknown, as_of: Time.utc(2026, 12, 15, 10) }].each do |qualifiers|
      incomplete = vocabulary.build(**reports.first.to_attributes, qualifiers:)
      expect(vocabulary.scope_key(incomplete)).to be_nil
      expect(vocabulary.compare(incomplete, reports.first)).to eq(:indeterminate)
      expect(vocabulary.compare(incomplete, incomplete)).to eq(:indeterminate)
    end
  end

  it "distinguishes a changed validity window and normalizes observation instants" do
    first = build(:window, "open", from: Date.new(2026, 1, 1), until: Date.new(2026, 1, 31))
    second = build(:window, "open", from: Date.new(2026, 1, 1), until: Date.new(2026, 2, 28))
    expect(other.compare(first, second)).to eq(:different_scope)
    expect(other.identity_key(first)).not_to eq(other.identity_key(second))
    same = vocabulary.build(**reports.first.to_attributes,
                            qualifiers: { population: ComparisonExample::Everyone,
                                          as_of: Time.new(2026, 12, 15, 14, 0, 0, "+04:00") })
    expect(vocabulary.compare(reports.first, same)).to eq(:equivalent)
  end

  it "does not merge compatible values and treats inclusive endpoints symmetrically" do
    exact = count(5)
    lower = ComparisonExample::AtLeastThree
    expect(vocabulary.compatible?(exact, lower)).to be(true)
    expect(vocabulary.equivalent?(exact, lower)).to be(false)
    expect(vocabulary.identity_key(exact)).not_to eq(vocabulary.identity_key(lower))
    expect(vocabulary.scope_key(exact)).to eq(vocabulary.scope_key(lower))
    {
      values.quantity(min: 3) => :compatible,
      values.quantity(max: 5) => :compatible,
      values.quantity(min: 5, max: 8) => :compatible,
      values.quantity(min: 7, max: 9) => :disjoint,
      values.quantity(max: 4) => :disjoint,
      values.quantity(4, approximate: true) => :indeterminate,
      values.unknown => :indeterminate,
      values.no_value => :disjoint
    }.each do |value, status|
      expect(vocabulary.compare(exact, count(value))).to eq(status)
      expect(vocabulary.compare(count(value), exact)).to eq(status)
    end
    expect(vocabulary.compare(count(0), count(values.unknown))).to eq(:indeterminate)
    expect(vocabulary.compare(count(0), count(values.no_value))).to eq(:disjoint)
  end

  it "normalizes exact unit ratios across amounts and both bounds without changing source text" do
    a = distance(values.quantity("+1.2000", unit: :km, min: "1.1", max: "1.30"))
    b = distance(values.quantity(1200, unit: :m, min: 1100, max: 1300))
    c = distance(values.quantity(120000, unit: :cm, min: 110000, max: 130000))
    expect([a, b, c].map { |s| vocabulary.identity_key(s) }.uniq.size).to eq(1)
    expect(vocabulary.compare(a, b)).to eq(:equivalent)
    expect(vocabulary.compare(a, distance(1300))).to eq(:compatible)
    expect(vocabulary.compare(a, distance(1301))).to eq(:disjoint)
    expect(a.value.amount_literal).to eq("+1.2000")
    expect(a.value.unit).to eq(:km)
    expect(Pglpg::Statements::Codec.load(Pglpg::Statements::Codec.dump(a), vocabulary:)).to eql(a)
    expect { distance(values.quantity(10, unit: :kg)) }.to raise_error(Pglpg::Statements::ValidationError)
  end

  it "checks numeric restrictions after applying the exact conversion factor" do
    registry = Pglpg::Statements.define do
      property :length do
        subject :Incident
        datatype :quantity, integer: true, minimum: 2
        unit :m, conversions: { km: 1000, cm: Rational(1, 100) }
      end
    end
    input = { subject: ComparisonExample::Incident, property: :length }
    a = registry.build(**input, value: values.quantity("0.002", unit: :km))
    b = registry.build(**input, value: values.quantity(200, unit: :cm))
    expect(registry.compare(a, b)).to eq(:equivalent)
    expect { registry.build(**input, value: values.quantity(100, unit: :cm)) }
      .to raise_error(Pglpg::Statements::ValidationError)
    expect { registry.build(**input, value: values.quantity(min: 210, unit: :cm)) }
      .to raise_error(Pglpg::Statements::ValidationError)
  end

  it "rejects ambiguous qualifier policies and inexact or nonpositive factors" do
    [{ ordered: :maybe }, { scope: :sometimes }].each do |options|
      expect do
        Pglpg::Statements.define do
          property :length do
            subject :Incident
            datatype :quantity
            qualifier :note, :string, **options
          end
        end
      end.to raise_error(Pglpg::Statements::ValidationError)
    end
    [{ m: 1 }, { km: 0 }, { km: -1 }, { cm: 0.01 }, { cm: "bogus" }].each do |factors|
      expect do
        Pglpg::Statements.define do
          property :length do
            subject :Incident
            datatype :quantity
            unit :m, conversions: factors
          end
        end
      end.to raise_error(Pglpg::Statements::ValidationError)
    end
  end

  it "avoids guessing a conversion when a property accepts arbitrary units" do
    a = build(:measurement, values.quantity(1, unit: :lb))
    b = build(:measurement, values.quantity(1, unit: :kg))
    expect(other.compare(a, b)).to eq(:indeterminate)
    expect(other.identity_key(a)).not_to eq(other.identity_key(b))
    expect(other.compare(a, build(:measurement, 1))).to eq(:indeterminate)
  end

  it "preserves date precision and only uses known calendar mappings" do
    day = build(:day, Date.new(2026, 3, 21))
    month = build(:day, values.date("2026-03", precision: :month))
    mapped = values.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day, gregorian: Date.new(2026, 3, 21))
    expect(other.compare(day, build(:day, mapped))).to eq(:equivalent)
    expect(other.compare(day, build(:day, mapped.with(gregorian: nil)))).to eq(:indeterminate)
    expect(other.compare(day, month)).to eq(:compatible)
    expect(other.compare(month, build(:day, Date.new(2026, 4, 1)))).to eq(:disjoint)
    expect(other.compare(day, build(:day, values.date("2026-03-21")))).to eq(:indeterminate)
  end

  it "keeps coordinate precision and globe without making up a spatial tolerance" do
    a = build(:position, values.coordinates("1.00", 2, precision: "0.1"))
    b = build(:position, values.coordinates(1, 2, precision: "0.10"))
    expect(other.compare(a, b)).to eq(:equivalent)
    expect(other.compare(a, build(:position, values.coordinates(1, 2)))).to eq(:indeterminate)
    expect(other.compare(a, build(:position, values.coordinates(1, 2, globe: :moon)))).to eq(:indeterminate)
  end
end
