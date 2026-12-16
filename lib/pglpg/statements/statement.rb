# frozen_string_literal: true

module Pglpg
  module Statements
    Quantity = Data.define(:amount, :unit) do
      def initialize(amount:, unit: nil)
        raise ArgumentError, "expected an exact integer quantity" unless amount.is_a?(Integer)
        raise ArgumentError, "expected a unit symbol" unless unit.nil? || unit.is_a?(Symbol)

        super
      end
    end

    PropertyValue = Data.define(:property, :value)

    Statement = Data.define(:subject, :main_value, :qualifiers, :definition_version) do
      def property = main_value.property
      def value = main_value.value
    end

    module Values
      def self.quantity(amount, unit: nil) = Quantity.new(amount:, unit:)
    end
  end
end
