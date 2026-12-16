# frozen_string_literal: true

require_relative "../examples/uncertainty"

RSpec.describe Pglpg::Statements::Values do
  let(:values) { described_class }

  def invalid(code)
    raise_error(Pglpg::Statements::ValidationError) { |error| expect(error.code).to eq(code) }
  end

  def count(value)
    IncidentExample::Vocabulary.build(subject: IncidentExample::Incident, property: :injured_count, value:)
  end

  it "keeps explicit absence and unknown distinct from zero and missing input" do
    expect(count(values.unknown).value).to equal(values.unknown)
    expect(count(values.no_value).value).to equal(values.no_value)
    expect(count(0).value.amount).to eq(0)
    expect([count(values.unknown), count(values.no_value), count(0)].uniq.size).to eq(3)
    expect { count(nil) }.to invalid(:invalid_value)
  end

  it "permits unknown object and qualifier values but still requires a real subject" do
    statement = IncidentExample::Vocabulary.build(subject: IncidentExample::Incident,
                                                  property: :occurred_at, value: values.no_value)
    expect(statement.value).to eq(values.no_value)
    expect(IncidentExample::Vocabulary.property_value(:population, values.unknown).value).to eq(values.unknown)
    expect { IncidentExample::Vocabulary.build(**statement.to_attributes, subject: values.unknown) }
      .to invalid(:invalid_ref)
  end

  it "preserves the original constructor for exact integer quantities" do
    original = Pglpg::Statements::Quantity.new(amount: 5, unit: :person)
    expect(original).to eql(values.quantity(5, unit: :person))
  end

  it "preserves decimal spelling, scale, sign and arbitrary precision" do
    literal = +"+12345678901234567890.123456789012345678900"
    quantity = values.quantity(literal, min: "1.000", unit: :km, approximate: true)
    literal.clear
    expect(quantity.amount_literal).to eq("+12345678901234567890.123456789012345678900")
    expect(quantity.amount).to eq(BigDecimal("12345678901234567890.1234567890123456789"))
    expect(quantity.min_literal).to eq("1.000")
    expect(quantity.unit).to eq(:km)
    expect(quantity).to be_approximate
    expect(quantity.amount_literal).to be_frozen
    expect(values.quantity(BigDecimal("-1.25")).amount).to eq(BigDecimal("-1.25"))
  end

  it "represents one-sided, two-sided and nominal intervals without filling unknown fields" do
    lower = values.quantity(min: 5)
    expect([lower.min, lower.amount, lower.max]).to eq([5, nil, nil])
    upper = values.quantity(max: 0)
    expect([upper.min, upper.amount, upper.max]).to eq([nil, nil, 0])
    range = values.quantity(min: -2, max: "3.5")
    expect(range.amount).to be_nil
    expect(range.max).to eq(BigDecimal("3.5"))
    estimate = values.quantity(3, min: 1, max: 3, approximate: true)
    expect(estimate).to be_approximate
    expect(values.quantity(3)).not_to be_approximate
    expect(count(lower).value).to eq(values.quantity(min: 5, unit: :person))
  end

  it "rejects inverted bounds, amounts outside the interval and empty quantities" do
    expect { values.quantity(min: "2.01", max: "2.00") }.to invalid(:invalid_bounds)
    expect { values.quantity(0, min: 1) }.to invalid(:invalid_bounds)
    expect { values.quantity(1, max: 0) }.to invalid(:invalid_bounds)
    expect { values.quantity }.to invalid(:invalid_value)
    expect { values.quantity(5, approximate: "yes") }.to invalid(:invalid_value)
  end

  it "refuses lossy numeric inputs, undeclared conversions and invalid count endpoints" do
    [0.1, Float::INFINITY, BigDecimal("NaN"), "NaN", "1e6", "1,234", "3 kg", "", false].each do |bad|
      expect { values.quantity(bad) }.to invalid(:invalid_decimal)
    end
    expect { count(values.quantity(1, unit: :kg)) }.to invalid(:unit_mismatch)
    expect { count(-1) }.to invalid(:invalid_value)
    expect { count(values.quantity(min: "1.1")) }.to invalid(:invalid_value)
    expect { count(values.quantity(max: -1)) }.to invalid(:invalid_value)
    expect(count(values.quantity("2.00")).value.amount_literal).to eq("2.00")
  end

  it "limits numeric constraints to quantity definitions" do
    expect do
      Pglpg::Statements.define do
        property :title do
          subject :Book
          datatype :string, integer: true
        end
      end
    end.to invalid(:invalid_definition)
  end

  it "does not infer date precision or introduce a day into partial sources" do
    day = values.date("2024-02-29", precision: :day)
    expect(day.to_date).to eq(Date.new(2024, 2, 29))
    unknown = values.date("2024-02-29")
    expect(unknown.precision).to be_nil
    [unknown, values.date("2024", precision: :year), values.date("2024-02", precision: :month)].each do |date|
      expect { date.to_date }.to invalid(:unsupported_conversion)
    end
    expect { values.date("2026-02-29", precision: :day) }.to invalid(:invalid_date)
    expect { values.date("2026-13", precision: :month) }.to invalid(:invalid_date)
    expect { values.date("2026", precision: :day) }.to invalid(:invalid_precision)
  end

  it "preserves the Jalali source and only uses an explicit corresponding day" do
    source = +"۱۴۰۵-۰۱-۰۱"
    date = values.date(source, calendar: :jalali, precision: :day)
    source.clear
    expect(date.literal).to eq("۱۴۰۵-۰۱-۰۱")
    expect(date.literal).to be_frozen
    expect { date.to_date }.to invalid(:unsupported_conversion)
    mapped = UncertaintyExample::RestoredDay
    expect([mapped.literal, mapped.calendar, mapped.precision]).to eq([date.literal, :jalali, :day])
    expect(mapped.to_date).to eq(Date.new(2026, 3, 21))
    expect { values.date("۱۴۰۵", calendar: :jalali, precision: :year, gregorian: Date.new(2026, 3, 21)) }
      .to invalid(:unsupported_conversion)
  end

  it "keeps coordinate precision separate from decimal scale and enforces degree limits" do
    point = values.coordinates(35.6892, "51.3890")
    expect(point.longitude_literal).to eq("51.3890")
    expect(point.latitude).to eq(BigDecimal("35.6892"))
    expect(point.precision).to be_nil
    expect(values.coordinates(-90, 180, precision: "0.010").precision).to eq(BigDecimal("0.01"))
    expect { values.coordinates(91, 0) }.to invalid(:invalid_coordinates)
    expect { values.coordinates(0, "-180.0001") }.to invalid(:invalid_coordinates)
    expect { values.coordinates(0, 0, precision: 0) }.to invalid(:invalid_precision)
    expect { values.coordinates(Float::NAN, 0) }.to invalid(:invalid_decimal)
  end
end
