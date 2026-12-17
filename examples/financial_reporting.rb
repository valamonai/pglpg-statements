# frozen_string_literal: true

require "pglpg/statements"

# Two filings can express the same amount in different units. A later
# reporting period gives a separate proposition, even at the same amount.
module FinancialReporting
  Vocabulary = Pglpg::Statements.define do
    property :revenue do
      subject :Company
      datatype :quantity
      unit :usd, conversions: { thousand_usd: 1000 }
      qualifier :year_ending, :date, scope: :required
    end
  end

  def self.revenue(amount, unit, year)
    Vocabulary.build(subject: Pglpg::Ref.new(:filings, :node, 1), property: :revenue,
                     value: Pglpg::Statements::Values.quantity(amount, unit: unit),
                     qualifiers: { year_ending: Date.new(year, 12, 31) })
  end

  def self.run
    original = revenue("1250.00", :usd, 2024)
    restated = revenue("1.25", :thousand_usd, 2024)
    following = revenue("1250.00", :usd, 2025)
    raise "unit conversion changed identity" unless Vocabulary.identity_key(original) == Vocabulary.identity_key(restated)
    raise "periods collapsed" unless Vocabulary.compare(original, following) == :different_scope

    codec = Pglpg::Statements::Codec
    restored = codec.load(codec.dump(restated), vocabulary: Vocabulary)
    raise "source precision lost" unless restored.eql?(restated)

    puts "The two 2024 filings agree. The 2025 figure belongs to a separate period."
  end
end

FinancialReporting.run if $PROGRAM_NAME == __FILE__
