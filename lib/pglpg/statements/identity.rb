# frozen_string_literal: true

require "digest/sha2"
require "json"

module Pglpg
  module Statements
    # Data equality includes the complete canonical content. A digest is a
    # lookup aid and is insufficient to establish identity on its own.
    IdentityKey = Data.define(:version, :canonical, :digest)

    class Identity
      VERSION = 1

      def self.for(vocabulary, statement, domain)
        unless statement.is_a?(Statement)
          raise ValidationError.new(:invalid_statement, [:statement], "expected a statement")
        end
        definition = vocabulary.definition_for(statement.property, version: statement.definition_version)
        new(definition, statement, domain)
      end

      def self.domain_name(domain)
        unless domain.nil? || ((domain.is_a?(String) || domain.is_a?(Symbol)) && !domain.empty?)
          raise ValidationError.new(:invalid_domain, [:domain], "expected a nonempty domain name")
        end

        domain&.to_s&.dup&.freeze
      end

      def initialize(definition, statement, domain)
        @domain = Identity.domain_name(domain)
        checked = definition.build(subject: statement.subject, value: statement.value, qualifiers: statement.qualifiers)
        @subject = NormalizedValue.encode(checked.subject)
        @property = definition.id
        @version = definition.version
        @value = NormalizedValue.encode(checked.value, definition)
        @qualifiers = normalize_groups(checked.qualifiers, definition)
        @scope = comparison_scope(definition)
      end

      def canonical
        serialize(:statement, @value, @qualifiers)
      end

      def identity_key
        key(canonical)
      end

      def scope_key
        key(serialize(:scope, @scope)) if @scope
      end

      def compare(other)
        return :different_scope unless @domain == other.domain && @subject == other.subject && @property == other.property
        return :indeterminate unless @version == other.version && @scope && other.scope
        return :indeterminate unless @scope.map(&:first) == other.scope.map(&:first)
        return :different_scope unless @scope == other.scope

        relation = NormalizedValue.compare(@value, other.value)
        return :compatible if relation == :equivalent && @qualifiers != other.qualifiers

        relation
      end

      protected

      attr_reader :domain, :subject, :property, :version, :value, :qualifiers, :scope

      private

      def normalize_groups(qualifiers, definition)
        groups = qualifiers.group_by(&:property)
        groups.keys.sort.map do |name|
          values = groups.fetch(name).map { |pair| NormalizedValue.encode(pair.value) }
          values.sort_by! { |v| JSON.generate(v) } unless definition.ordered_qualifiers.include?(name)
          [name, values]
        end
      end

      def comparison_scope(definition)
        groups = @qualifiers.select { |name, _| definition.scope.key?(name) }
        names = groups.map(&:first)
        return if definition.scope.any? { |name, mode| mode == :required && !names.include?(name) }
        return if groups.any? { |_, values| values.any? { |v| incomplete?(v) } }

        groups
      end

      def incomplete?(value)
        value.first == :unknown || (value.first == :source_date && value[2].nil?)
      end

      def serialize(kind, *content)
        JSON.generate(["pglpg-statements", VERSION, kind, @domain, @subject, @property, @version, *content]).freeze
      end

      def key(bytes)
        IdentityKey.new(VERSION, bytes, Digest::SHA256.hexdigest(bytes).freeze)
      end
    end
    private_constant :Identity
  end
end
