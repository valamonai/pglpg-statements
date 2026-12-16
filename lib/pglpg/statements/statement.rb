# frozen_string_literal: true

module Pglpg
  module Statements
    Quantity = Data.define(:amount, :unit) do
      def initialize(amount:, unit: nil)
        unless amount.is_a?(Integer)
          raise ValidationError.new(:invalid_value, [:amount], "expected an exact integer quantity")
        end
        unless unit.nil? || unit.is_a?(Symbol)
          raise ValidationError.new(:invalid_value, [:unit], "expected a unit symbol")
        end

        super
      end
    end

    PropertyValue = Data.define(:property, :value) do
      def initialize(property:, value:)
        unless property.is_a?(Symbol)
          raise ValidationError.new(:invalid_property, [:property], "expected a property symbol")
        end

        snapshot = case value
                   when String then -value
                   when Time, Date then value.dup.freeze
                   when Quantity, Integer then value
                   when Ref
                     Values.node!(value, [:value])
                   else
                     raise ValidationError.new(:invalid_value, [:value], "unsupported property value")
                   end
        super(property:, value: snapshot)
      end
    end

    Statement = Data.define(:subject, :main_value, :qualifiers, :definition_version) do
      def initialize(subject:, main_value:, qualifiers:, definition_version:)
        Values.node!(subject, [:subject])
        unless main_value.is_a?(PropertyValue)
          raise ValidationError.new(:invalid_value, [:value], "expected a PropertyValue")
        end
        unless qualifiers.is_a?(Array) && qualifiers.all?(PropertyValue)
          raise ValidationError.new(:invalid_qualifiers, [:qualifiers], "expected an array of PropertyValue objects")
        end
        unless definition_version.is_a?(Integer) && definition_version.positive?
          raise ValidationError.new(:invalid_version, [:definition_version], "expected a positive version")
        end

        super(subject:, main_value:, qualifiers: qualifiers.dup.freeze, definition_version:)
      end

      def property = main_value.property
      def value = main_value.value

      # Ruby inputs for Vocabulary#build, including the exact definition.
      def to_attributes
        { subject:, property:, value:, qualifiers:, definition_version: }
      end
    end

    module Values
      def self.quantity(amount, unit: nil) = Quantity.new(amount:, unit:)

      def self.node!(ref, path, graph: nil)
        unless ref.is_a?(Ref) && ref.node?
          raise ValidationError.new(:invalid_ref, path, "expected a node reference")
        end
        if graph && ref.graph != graph
          raise ValidationError.new(:graph_mismatch, path, "all references must belong to the same graph")
        end
        ref
      end

      def self.normalize(type, value, path, graph: nil, unit: nil)
        case type
        when :concept then return node!(value, path, graph:)
        when :quantity
          return quantity(value, unit:) if value.is_a?(Integer)
          if value.is_a?(Quantity)
            if unit && value.unit && unit != value.unit
              raise ValidationError.new(:unit_mismatch, path, "unexpected unit")
            end
            return value if value.unit || !unit

            return value.with(unit:)
          end
        when :string then return value if value.is_a?(String)
        when :datetime then return value if value.is_a?(Time)
        when :date then return value if value.instance_of?(Date)
        end
        raise ValidationError.new(:invalid_value, path, "expected #{type}")
      end
    end
  end
end
