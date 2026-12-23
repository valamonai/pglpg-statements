# frozen_string_literal: true

module Pglpg
  module Statements
    # Refs contain graph, kind and ID. Storage checks their visible labels.
    PropertyDefinition = Data.define(:id, :version, :subject, :object, :symmetric, :datatype, :unit,
                                     :integer, :minimum, :qualifiers, :ordered_qualifiers, :scope, :conversions,
                                     :labels, :descriptions, :aliases) do
      def build(subject:, value:, qualifiers: {})
        Values.node!(subject, [:subject])
        main = main_value(value, graph: subject.graph)
        if symmetric && main.value.is_a?(Ref) && main.value.id < subject.id
          subject, main = main.value, PropertyValue.new(id, subject)
        end
        Statement.new(subject, main, normalize_qualifiers(qualifiers, subject.graph), version)
      end

      def main_value(value, graph:)
        normalized = Values.normalize(datatype || :concept, value, [:value], graph:, unit:, conversions:)
        validate_quantity!(normalized) if normalized.is_a?(Quantity) && (integer || minimum)
        PropertyValue.new(id, normalized)
      end

      def qualifier_value(name, value)
        pair(name, value, [:qualifiers, name])
      end

      private

      def validate_quantity!(quantity)
        %i[amount min max].each do |field|
          number = quantity.public_send(field)
          next unless number

          number = number.to_r * conversions.fetch(quantity.unit, 1)
          if integer && number != number.to_i
            raise ValidationError.new(:invalid_value, [:value, field], "expected an integer count")
          end
          if minimum && number < minimum
            raise ValidationError.new(:invalid_value, [:value, field], "value below the declared minimum")
          end
        end
      end

      def normalize_qualifiers(input, graph)
        case input
        when Hash
          input.map { |name, value| pair(name, value, [:qualifiers, name], graph:) }
        when Array
          input.each_with_index.map do |item, index|
            unless item.is_a?(PropertyValue)
              raise ValidationError.new(:invalid_qualifier, [:qualifiers, index], "expected a PropertyValue")
            end
            pair(item.property, item.value, [:qualifiers, index, item.property], graph:)
          end
        else
          raise ValidationError.new(:invalid_qualifiers, [:qualifiers], "expected a hash or array of qualifiers")
        end
      end

      def pair(name, value, path, graph: nil)
        type = qualifiers.fetch(name) do
          raise ValidationError.new(:unknown_qualifier, path, "unknown qualifier for #{id}")
        end
        PropertyValue.new(name, Values.normalize(type, value, path, graph:))
      end
    end
  end
end
