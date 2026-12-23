# frozen_string_literal: true

module Pglpg
  module Statements
    # Each value becomes a tagged tuple of JSON primitives. Use reduced
    # fractions for exact arithmetic, independent of decimal spelling.
    module NormalizedValue
      module_function

      def encode(value, definition = nil)
        case value
        when Values.unknown, Values.no_value then [value.kind]
        when Ref then [:node, value.graph, value.id.to_s]
        when true, false then [:boolean, value]
        when String then [:string, value]
        when Time then [:instant, value.to_r.to_s]
        when Date then [:date, :day, value.jd, value.jd]
        when CalendarDate then date(value)
        when Quantity
          scale = definition ? definition.conversions.fetch(value.unit, 1) : 1
          numbers = [value.amount, value.min, value.max].map { |n| n && (n.to_r * scale).to_s }
          [:quantity, definition&.unit || value.unit, *numbers, value.approximate?]
        when Coordinates
          [:coordinates, value.globe, value.latitude.to_r.to_s, value.longitude.to_r.to_s,
           value.precision&.to_r&.to_s]
        else
          raise ValidationError.new(:invalid_value, [:value], "unsupported value for normalization")
        end
      end

      def date(value)
        if value.precision == :day && (value.calendar == :gregorian || value.gregorian)
          return encode(value.to_date)
        end
        if value.calendar == :gregorian && value.precision
          year, month = value.literal.split("-").map(&:to_i)
          first, last = value.precision == :year ? [1, 12] : [month, month]
          return [:date, value.precision, Date.new(year, first, 1, Date::GREGORIAN).jd,
                  Date.new(year, last, -1, Date::GREGORIAN).jd]
        end

        [:source_date, value.calendar, value.precision, value.literal]
      end

      def compare(left, right)
        return :equivalent if left == right
        return :indeterminate if left.first == :unknown || right.first == :unknown
        return :disjoint if left.first == :no_value || right.first == :no_value
        return :indeterminate unless left.first == right.first

        case left.first
        when :quantity
          return :indeterminate unless left[1] == right[1]

          overlap(quantity_interval(left), quantity_interval(right))
        when :date then overlap(left.last(2), right.last(2))
        when :coordinates, :source_date then :indeterminate
        else :disjoint
        end
      end

      def quantity_interval(tuple)
        _, _, amount, lower, upper, approximate = tuple
        if lower || upper
          [lower && Rational(lower), upper && Rational(upper)]
        elsif !approximate
          number = Rational(amount)
          [number, number]
        end
      end

      def overlap(left, right)
        return :indeterminate unless left && right
        return :disjoint if left.last && right.first && left.last < right.first
        return :disjoint if right.last && left.first && right.last < left.first

        :compatible
      end
    end
    private_constant :NormalizedValue
  end
end
