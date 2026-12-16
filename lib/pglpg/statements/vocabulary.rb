# frozen_string_literal: true

module Pglpg
  module Statements
    # A definition knows the expected labels. Only storage can check the
    # visible labels of a Ref because a pglpg Ref carries no schema type.
    Definition = Data.define(:subject, :object, :datatype, :unit, :qualifiers, :labels, :descriptions, :version)
    private_constant :Definition

    class Declaration
      TYPES = %i[quantity string concept datetime date].freeze

      def initialize
        @qualifiers = {}
        @labels = {}
        @descriptions = {}
      end

      def subject(type) = @subject = type
      def object(type) = @object = type
      def datatype(type) = @datatype = type
      def unit(name) = @unit = name

      def qualifier(name, type)
        raise ArgumentError, "expected a qualifier symbol" unless name.is_a?(Symbol)
        raise ArgumentError, "duplicate qualifier #{name}" if @qualifiers.key?(name)
        raise ArgumentError, "unsupported qualifier type #{type}" unless TYPES.include?(type)
        @qualifiers[name] = type
      end

      def label(**translations) = @labels.merge!(translations)
      def description(**translations) = @descriptions.merge!(translations)

      def finish(version)
        raise ArgumentError, "expected a subject type" unless @subject.is_a?(Symbol)
        raise ArgumentError, "declare exactly one object or datatype" unless [@object, @datatype].compact.size == 1
        raise ArgumentError, "expected an object type" unless @object.nil? || @object.is_a?(Symbol)
        raise ArgumentError, "unsupported datatype #{@datatype}" unless @datatype.nil? || TYPES.include?(@datatype)
        raise ArgumentError, "expected a unit symbol" unless @unit.nil? || @unit.is_a?(Symbol)
        raise ArgumentError, "units require quantities" if @unit && @datatype != :quantity

        Definition.new(@subject, @object, @datatype, @unit, @qualifiers.freeze,
                       @labels.transform_values { |v| -String(v) }.freeze,
                       @descriptions.transform_values { |v| -String(v) }.freeze, version)
      end
    end
    private_constant :Declaration

    class Vocabulary
      def initialize(&block)
        @definitions = {}
        instance_eval(&block)
        @definitions.freeze
        freeze
      end

      def for(context, storage: nil)
        Session.new(self, context, storage)
      end

      def build(subject:, property:, value:, qualifiers: {})
        definition = definition_for(property)
        node!(subject)
        normalized = normalize(definition.datatype || :concept, value, definition.unit)
        pairs = qualifiers.is_a?(Hash) ? qualifiers.map { |k, v| PropertyValue.new(k, v) } : qualifiers
        raise ArgumentError, "expected a hash or array of qualifiers" unless pairs.is_a?(Array)

        qualified = pairs.map do |pair|
          raise ArgumentError, "expected a PropertyValue" unless pair.is_a?(PropertyValue)
          type = definition.qualifiers.fetch(pair.property) { raise ArgumentError, "unknown qualifier #{pair.property}" }
          PropertyValue.new(pair.property, normalize(type, pair.value))
        end
        main = PropertyValue.new(property, normalized)
        [main, *qualified].each do |pair|
          if pair.value.is_a?(Ref) && pair.value.graph != subject.graph
            raise ArgumentError, "all references must belong to the same graph"
          end
        end
        Statement.new(subject, main, qualified.freeze, definition.version)
      end

      def property_value(name, value)
        types = @definitions.values.filter_map { |definition| definition.qualifiers[name] }.uniq
        raise ArgumentError, "unknown or ambiguous qualifier #{name}" unless types.one?
        PropertyValue.new(name, normalize(types.first, value))
      end

      def definition_for(property)
        @definitions.fetch(property) { raise ArgumentError, "unknown property #{property}" }
      end

      private

      def property(name, version: 1, &block)
        raise ArgumentError, "expected a property symbol" unless name.is_a?(Symbol)
        raise ArgumentError, "duplicate property #{name}" if @definitions.key?(name)
        raise ArgumentError, "expected a positive version" unless version.is_a?(Integer) && version.positive?

        declaration = Declaration.new
        declaration.instance_eval(&block)
        @definitions[name] = declaration.finish(version)
      end

      def node!(ref)
        raise ArgumentError, "expected a node reference" unless ref.is_a?(Ref) && ref.node?
        ref
      end

      def normalize(type, value, unit = nil)
        case type
        when :concept then return node!(value)
        when :quantity
          return Values.quantity(value, unit:) unless value.is_a?(Quantity)
          raise ArgumentError, "unexpected unit" if unit && value.unit && unit != value.unit
          return value if value.unit || !unit

          return value.with(unit:)
        when :string then return -value if value.is_a?(String)
        when :datetime then return value.dup.freeze if value.is_a?(Time)
        when :date then return value.dup.freeze if value.instance_of?(Date)
        end
        raise ArgumentError, "expected #{type}"
      end
    end
  end
end
