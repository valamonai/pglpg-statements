# frozen_string_literal: true

require "pglpg/statements"

module ComparisonExample
  Vocabulary = Pglpg::Statements.define do
    property :injured_count do
      subject :Incident
      datatype :quantity, integer: true, minimum: 0
      unit :person
      qualifier :population, :concept, scope: :required
      qualifier :as_of, :datetime, scope: :required
    end

    property :distance do
      subject :Incident
      datatype :quantity
      unit :m, conversions: { km: 1000, cm: "0.01" }
    end
  end

  Incident = Pglpg::Ref.new(:events, :node, 1)
  Everyone = Pglpg::Ref.new(:events, :node, 2)
  Children = Pglpg::Ref.new(:events, :node, 3)

  def self.count(value, population: Everyone, hour: 10)
    Vocabulary.build(subject: Incident, property: :injured_count, value:,
                     qualifiers: { population:, as_of: Time.utc(2026, 12, 15, hour) })
  end

  Reports = [count(5), count(5), count(3, population: Children), count(7, hour: 18), count(4)].freeze
  AtLeastThree = count(Pglpg::Statements::Values.quantity(min: 3))
end

if $PROGRAM_NAME == __FILE__
  example = ComparisonExample
  vocabulary = example::Vocabulary
  reports = example::Reports
  puts "Statements: #{reports.map { |s| vocabulary.identity_key(s) }.uniq.size}"
  puts "Comparison scopes: #{reports.map { |s| vocabulary.scope_key(s) }.uniq.size}"
  puts "5 and at least 3: #{vocabulary.compare(reports.first, example::AtLeastThree)}"
end
