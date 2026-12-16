# frozen_string_literal: true

module Pglpg
  module Statements
    # All structural labels come from the vocabulary, never stored input.
    module GraphSchema
      module_function

      def subject_edge(definition) = :"SUBJECT_#{definition.subject}"
      def object_label(definition) = definition.object || (:Concept if definition.datatype == :concept)
      def object_edge(label) = :"OBJECT_#{label}"
      def entity_type(label) = :"EntityStatement_#{label}"
      def canonical_type(type) = :"Canonical#{type}"

      def declare(dsl, definitions)
        dsl.node :Statement, abstract: true do
          property :property_id, :string, required: true
          property :definition_version, :integer, required: true
          property :qualifier_names, :list, of: :string, required: true
          property :qualifier_values, :list, of: :string, required: true
        end
        dsl.node :ScalarStatement, extends: :Statement do
          property :scalar, :string, required: true
          property :amount, :decimal
          property :lower_bound, :decimal
          property :upper_bound, :decimal
          property :unit, :string
          property :approximate, :boolean
        end
        dsl.node :EntityStatement, extends: :Statement, abstract: true

        # One inherited key across all canonical types. Independent occurrences
        # retain their original labels and have no uniqueness requirement.
        dsl.node :CanonicalStatement, extends: :Statement, abstract: true do
          property :identity_domain, :string, required: true
          property :identity_version, :integer, required: true
          property :identity_digest, :string, required: true
          key :identity_domain, :identity_version, :identity_digest
        end
        dsl.node canonical_type(:ScalarStatement), extends: %i[ScalarStatement CanonicalStatement]

        definitions.uniq(&:subject).each do |definition|
          dsl.edge subject_edge(definition), from: :Statement, to: definition.subject
        end
        definitions.filter_map { |definition| object_label(definition) }.uniq.each do |label|
          dsl.node entity_type(label), extends: :EntityStatement
          dsl.node canonical_type(entity_type(label)), extends: [entity_type(label), :CanonicalStatement]
          dsl.edge object_edge(label), from: entity_type(label), to: label
        end
        return unless definitions.any? { |d| d.qualifiers.value?(:concept) }

        dsl.edge :QUALIFIER, from: :Statement, to: :Concept do
          property :qualifier, :string, required: true
          property :position, :integer, required: true
        end
      end
    end
    private_constant :GraphSchema
  end
end
