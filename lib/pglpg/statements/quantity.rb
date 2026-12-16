# frozen_string_literal: true

module Pglpg
  module Statements
    Quantity = Data.define(:amount_literal, :unit, :min_literal, :max_literal, :approximate) do
      def initialize(amount: nil, amount_literal: amount, unit: nil, min_literal: nil, max_literal: nil, approximate: false)
        unless unit.nil? || unit.is_a?(Symbol)
          raise ValidationError.new(:invalid_value, [:unit], "expected a unit symbol")
        end
        unless [true, false].include?(approximate)
          raise ValidationError.new(:invalid_value, [:approximate], "expected a boolean")
        end

        super(amount_literal: literal(amount_literal, :amount), unit:,
              min_literal: literal(min_literal, :min), max_literal: literal(max_literal, :max), approximate:)
        validate_bounds!
      end

      def amount = Decimal.number(amount_literal)
      def min = Decimal.number(min_literal)
      def max = Decimal.number(max_literal)
      def approximate? = approximate

      private

      def literal(value, field)
        Decimal.literal(value, field) unless value.nil?
      end

      def validate_bounds!
        number = amount
        lower = min
        upper = max
        unless number || lower || upper
          raise ValidationError.new(:invalid_value, [:amount], "provide an amount or at least one bound")
        end
        if lower && upper && lower > upper
          raise ValidationError.new(:invalid_bounds, [:min], "minimum exceeds maximum")
        end
        if number && ((lower && number < lower) || (upper && number > upper))
          raise ValidationError.new(:invalid_bounds, [:amount], "amount lies outside the bounds")
        end
      end
    end
  end
end
