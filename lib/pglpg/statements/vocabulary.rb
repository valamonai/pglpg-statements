# frozen_string_literal: true

module Pglpg
  module Statements
    class Vocabulary
      def initialize(&block)
        @definitions = {}
        instance_eval(&block)
        @definitions.each_value(&:freeze)
        @definitions.freeze
        @latest = @definitions.transform_values { |history| history.fetch(history.keys.max) }.freeze
        freeze
      end

      def declare_on(dsl)
        GraphSchema.declare(dsl, @definitions.values.flat_map(&:values))
        nil
      end

      def for(context, storage: nil)
        storage = GraphStorage.new if storage == :graph
        Session.new(self, context, storage)
      end

      def canonicalize(statement, domain: nil)
        Identity.new(self, statement, domain).canonical
      end

      def identity_key(statement, domain: nil)
        Identity.new(self, statement, domain).identity_key
      end

      def scope_key(statement, domain: nil)
        Identity.new(self, statement, domain).scope_key
      end

      def compare(left, right)
        Identity.new(self, left, nil).compare(Identity.new(self, right, nil))
      end

      def equivalent?(left, right) = compare(left, right) == :equivalent
      def compatible?(left, right) = %i[equivalent compatible].include?(compare(left, right))

      def versions_for(property)
        history_for(property).keys.sort.freeze
      end

      def definition_for(property, version: latest_version(property))
        history_for(property).fetch(version) do
          raise ValidationError.new(:unknown_version, [:definition_version], "unknown version in this vocabulary")
        end
      end

      def build(subject:, property:, value:, qualifiers: {}, definition_version: latest_version(property))
        definition_for(property, version: definition_version).build(subject:, value:, qualifiers:)
      end

      # Standalone names are interpreted against current definitions only.
      # Use definition_for(..., version:).qualifier_value for historical input.
      def property_value(name, value)
        types = @latest.values.filter_map { |definition| definition.qualifiers[name] }.uniq
        path = [:qualifiers, name]
        raise ValidationError.new(:unknown_qualifier, path, "unknown qualifier") if types.empty?
        raise ValidationError.new(:ambiguous_qualifier, path, "ambiguous qualifier") unless types.one?

        PropertyValue.new(name, Values.normalize(types.first, value, path))
      end

      private

      def history_for(property)
        @definitions.fetch(property) { unknown_property! }
      end

      def latest_version(property)
        @latest.fetch(property) { unknown_property! }.version
      end

      def unknown_property!
        raise ValidationError.new(:unknown_property, [:property], "unknown property")
      end

      def property(name, version: 1, &block)
        unless name.is_a?(Symbol)
          raise ValidationError.new(:invalid_property, [:property], "expected a property symbol")
        end
        unless version.is_a?(Integer) && version.positive?
          raise ValidationError.new(:invalid_version, [name, :version], "expected a positive version")
        end

        history = @definitions[name] ||= {}
        if history.key?(version)
          raise ValidationError.new(:duplicate_property, [name, version], "duplicate property version")
        end
        raise ValidationError.new(:invalid_definition, [name, version], "missing declaration") unless block

        declaration = Declaration.new(name, version)
        declaration.instance_eval(&block)
        history[version] = declaration.finish
      end
    end
  end
end
