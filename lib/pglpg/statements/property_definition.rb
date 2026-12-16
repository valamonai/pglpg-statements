# frozen_string_literal: true

module Pglpg
  module Statements
    # Refs contain graph, kind and ID. Storage checks their visible labels.
    PropertyDefinition = Data.define(:id, :version, :subject, :object, :datatype, :unit,
                                     :qualifiers, :labels, :descriptions, :aliases) do
      def build(subject:, value:, qualifiers: {})
        Values.node!(subject, [:subject])
        normalized = Values.normalize(datatype || :concept, value, [:value], graph: subject.graph, unit:)
        main = PropertyValue.new(id, normalized)
        Statement.new(subject, main, normalize_qualifiers(qualifiers, subject.graph), version)
      end

      def qualifier_value(name, value)
        pair(name, value, [:qualifiers, name])
      end

      private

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
