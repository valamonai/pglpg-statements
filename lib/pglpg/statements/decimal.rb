# frozen_string_literal: true

require "bigdecimal"

module Pglpg
  module Statements
    # A decimal's lexical form preserves signs and trailing zeros across JSON.
    module Decimal
      def self.literal(value, field)
        text = case value
               when Integer then value.to_s
               when BigDecimal then value.to_s("F") if value.finite?
               when String then value
               end
        unless text && /\A[+-]?\d+(?:\.\d+)?\z/.match?(text)
          raise ValidationError.new(:invalid_decimal, [field], "expected a finite plain decimal")
        end
        -text
      end

      def self.number(text)
        return if text.nil?

        text.include?(".") ? BigDecimal(text) : Integer(text, 10)
      end
    end
    private_constant :Decimal
  end
end
