# frozen_string_literal: true

require "pglpg/statements"

RSpec.describe "Validity scope for typed statements" do
  let(:values) { Pglpg::Statements::Values }
  let(:codec) { Pglpg::Statements::Codec }
  let(:subject_ref) { Pglpg::Ref.new(:surveys, :node, 1) }
  let(:start_day) { Date.new(2026, 3, 21) }
  let(:mapped_start) do
    values.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day, gregorian: start_day)
  end
  let(:end_month) { values.date("2026-04", precision: :month) }
  let(:vocabulary) do
    Pglpg::Statements.define do
      property :open do
        subject :Route
        datatype :boolean
        qualifier :valid_from, :date, scope: :optional
        qualifier :valid_to, :date, scope: :optional
      end
      property :length do
        subject :Route
        datatype :quantity
        unit :m, conversions: { km: 1000 }
        qualifier :valid_from, :date, scope: :optional
        qualifier :valid_to, :date, scope: :optional
      end
    end
  end

  def build(property, value, **qualifiers)
    vocabulary.build(subject: subject_ref, property:, value:, qualifiers:)
  end

  def round_trip(statement)
    decoded = codec.load(codec.dump(statement), vocabulary:)
    expect(decoded).to eql(statement)
    decoded
  end

  it "compares false within a scope shared by exact dates in two calendars" do
    original = build(:open, false, valid_from: mapped_start, valid_to: end_month)
    decoded = round_trip(original)
    same_scope = { valid_from: start_day, valid_to: end_month }
    closed = build(:open, false, **same_scope)
    open = build(:open, true, **same_scope)

    expect(decoded.value).to be(false)
    expect(vocabulary.scope_key(decoded)).to eq(vocabulary.scope_key(closed))
    expect(vocabulary.scope_key(decoded)).to eq(vocabulary.scope_key(open))
    expect(vocabulary.compare(decoded, closed)).to eq(:equivalent)
    expect(vocabulary.compare(decoded, open)).to eq(:disjoint)
  end

  it "compares equivalent quantities and distinguishes missing or more precise scope bounds" do
    original = build(:length, values.quantity("1.2", unit: :km), valid_from: start_day, valid_to: end_month)
    decoded = round_trip(original)
    meters = values.quantity(1200, unit: :m)
    same_window = build(:length, meters, valid_from: start_day, valid_to: end_month)
    exact_end = build(:length, meters, valid_from: start_day, valid_to: Date.new(2026, 4, 30))
    open_end = build(:length, meters, valid_from: start_day)

    expect(vocabulary.identity_key(decoded)).to eq(vocabulary.identity_key(same_window))
    expect(vocabulary.compare(decoded, same_window)).to eq(:equivalent)
    expect(vocabulary.scope_key(decoded)).not_to eq(vocabulary.scope_key(exact_end))
    expect(vocabulary.compare(decoded, exact_end)).to eq(:different_scope)
    expect(vocabulary.scope_key(open_end)).to be_a(Pglpg::Statements::IdentityKey)
    expect(vocabulary.scope_key(decoded)).not_to eq(vocabulary.scope_key(open_end))
    expect(vocabulary.compare(decoded, open_end)).to eq(:indeterminate)
  end
end
