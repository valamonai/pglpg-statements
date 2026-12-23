# frozen_string_literal: true

module Pglpg
  module Statements
    PropertyValue = Data.define(:property, :value) do
      def initialize(property:, value:)
        unless property.is_a?(Symbol)
          raise ValidationError.new(:invalid_property, [:property], "expected a property symbol")
        end

        snapshot = case value
                   when String then -value
                   when Time, Date then value.dup.freeze
                   when true, false, Quantity, Integer, CalendarDate, Coordinates then value
                   when Values.unknown, Values.no_value then value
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
  end
end
