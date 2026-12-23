# frozen_string_literal: true

module Pglpg
  module Statements
    class Declaration
      TYPES = %i[quantity string boolean concept datetime date coordinates].freeze

      def initialize(id, version)
        @id = id
        @version = version
        @fields = {}
        @qualifiers = {}
        @ordered_qualifiers = []
        @scope = {}
        @conversions = {}
        @labels = {}
        @descriptions = {}
        @aliases = {}
      end

      def subject(label) = field(:subject, label)

      def object(label, symmetric: false)
        field(:object, label)
        invalid([:symmetric], "expected a boolean symmetric flag") unless [true, false].include?(symmetric)
        @symmetric = symmetric
      end

      def unit(name, conversions: {})
        field(:unit, name)
        invalid([:unit], "expected a unit conversion map") unless conversions.is_a?(Hash)
        conversions.each do |source, factor|
          path = [:unit, source]
          invalid(path, "expected a distinct source unit symbol") unless source.is_a?(Symbol) && source != name
          ratio = conversion_ratio(factor)
          invalid(path, "expected a positive exact conversion factor") unless ratio&.positive?
          @conversions[source] = ratio
        end
      end

      def datatype(type, integer: false, minimum: nil)
        field(:datatype, type)
        unless [true, false].include?(integer) && (minimum.nil? || minimum.is_a?(Integer))
          invalid([:datatype], "expected an integer flag and an optional integer minimum")
        end
        if type != :quantity && (integer || minimum)
          invalid([:datatype], "numeric restrictions require a quantity")
        end
        @integer = integer
        @minimum = minimum
      end

      def qualifier(name, type, ordered: false, scope: :optional)
        path = [:qualifiers, name]
        invalid(path, "expected a qualifier symbol") unless name.is_a?(Symbol)
        duplicate(path) if @qualifiers.key?(name)
        invalid(path, "unsupported qualifier type") unless TYPES.include?(type)
        invalid(path, "expected a boolean ordered flag") unless [true, false].include?(ordered)
        invalid(path, "invalid qualifier scope") unless [:optional, :required, false].include?(scope)
        @qualifiers[name] = type
        @ordered_qualifiers << name if ordered
        @scope[name] = scope if scope
      end

      def label(**translations) = translate(:labels, @labels, translations)
      def description(**translations) = translate(:descriptions, @descriptions, translations)
      def aliases(**translations) = translate(:aliases, @aliases, translations)

      def finish
        invalid([:subject], "expected a subject type") unless @fields.key?(:subject)
        if @fields.key?(:object) == @fields.key?(:datatype)
          invalid([:value], "declare exactly one object or datatype")
        end
        if @fields.key?(:unit) && @fields[:datatype] != :quantity
          invalid([:unit], "units require quantities")
        end

        if @symmetric && @fields[:subject] != @fields[:object]
          invalid([:symmetric], "symmetric endpoints require the same label")
        end

        PropertyDefinition.new(
          symmetric: @symmetric || false,
          id: @id, version: @version, subject: @fields[:subject], object: @fields[:object],
          datatype: @fields[:datatype], unit: @fields[:unit], integer: @integer || false, minimum: @minimum,
          qualifiers: @qualifiers.freeze, ordered_qualifiers: @ordered_qualifiers.freeze,
          scope: @scope.freeze, conversions: @conversions.freeze,
          labels: @labels.freeze, descriptions: @descriptions.freeze, aliases: @aliases.freeze
        )
      end

      private

      def conversion_ratio(factor)
        return factor if factor.is_a?(Rational)

        Decimal.literal(factor, :factor).to_r
      rescue ValidationError
        nil
      end

      def field(name, value)
        duplicate([name]) if @fields.key?(name)
        invalid([name], "expected a symbol for #{name}") unless value.is_a?(Symbol)
        invalid([name], "unsupported datatype") if name == :datatype && !TYPES.include?(value)
        @fields[name] = value
      end

      def translate(kind, target, translations)
        translations.each do |locale, text|
          path = [kind, locale]
          invalid(path, "expected a locale symbol") unless locale.is_a?(Symbol)
          duplicate(path) if target.key?(locale)
          if kind == :aliases
            invalid(path, "expected an array of aliases") unless text.is_a?(Array) && text.all?(String)
            target[locale] = text.map { |word| -word }.freeze
          else
            invalid(path, "expected a translation string") unless text.is_a?(String)
            target[locale] = -text
          end
        end
      end

      def duplicate(path)
        raise ValidationError.new(:duplicate_declaration, [@id, @version, *path], "duplicate declaration")
      end

      def invalid(path, message)
        raise ValidationError.new(:invalid_definition, [@id, @version, *path], message)
      end
    end
    private_constant :Declaration
  end
end
