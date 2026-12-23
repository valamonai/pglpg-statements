# frozen_string_literal: true

module Pglpg
  module Statements
    module Values
      # Only absence of a statement is represented by nil.
      Special = Data.define(:kind)
      UNKNOWN = Special.new(:unknown)
      NO_VALUE = Special.new(:no_value)
      private_constant :Special, :UNKNOWN, :NO_VALUE

      def self.unknown = UNKNOWN
      def self.no_value = NO_VALUE
      def self.special?(value) = UNKNOWN.eql?(value) || NO_VALUE.eql?(value)

      def self.quantity(amount = nil, unit: nil, min: nil, max: nil, approximate: false)
        Quantity.new(amount_literal: amount, unit:, min_literal: min, max_literal: max, approximate:)
      end

      def self.date(literal, calendar: :gregorian, precision: nil, gregorian: nil)
        CalendarDate.new(literal:, calendar:, precision:, gregorian:)
      end

      def self.coordinates(latitude, longitude, precision: nil, globe: :earth)
        Coordinates.new(latitude_literal: latitude, longitude_literal: longitude, precision_literal: precision, globe:)
      end

      def self.node!(ref, path, graph: nil)
        unless ref.is_a?(Ref) && ref.node?
          raise ValidationError.new(:invalid_ref, path, "expected a node reference")
        end
        if graph && ref.graph != graph
          raise ValidationError.new(:graph_mismatch, path, "all references must belong to the same graph")
        end
        ref
      end

      def self.normalize(type, value, path, graph: nil, unit: nil, conversions: {})
        return value if special?(value)

        case type
        when :concept then return node!(value, path, graph:)
        when :quantity
          if value.is_a?(Integer) || (value.is_a?(BigDecimal) && value.finite?)
            return quantity(value, unit:)
          end
          if value.is_a?(Quantity)
            if unit && value.unit && unit != value.unit && !conversions.key?(value.unit)
              raise ValidationError.new(:unit_mismatch, path, "unexpected unit")
            end
            return value if value.unit || !unit

            return value.with(unit:)
          end
        when :boolean then return value if value.equal?(true) || value.equal?(false)
        when :string then return value if value.is_a?(String)
        when :datetime then return value if value.is_a?(Time)
        when :date then return value if value.instance_of?(Date) || value.is_a?(CalendarDate)
        when :coordinates then return value if value.is_a?(Coordinates)
        end
        raise ValidationError.new(:invalid_value, path, "expected #{type}")
      end
    end
  end
end
