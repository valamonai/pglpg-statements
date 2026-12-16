# frozen_string_literal: true

module Pglpg
  module Statements
    Record = Data.define(:ref, :statement)

    # Every call goes through the session's viewer-bound pglpg context.
    class GraphStorage
      def initialize(node_attrs: {}, edge_attrs: {})
        @node_attrs = node_attrs.dup.freeze
        @edge_attrs = edge_attrs.dup.freeze
        freeze
      end

      def reify(context, statement, definition:)
        object = GraphSchema.object_label(definition) if statement.value.is_a?(Ref)
        type = object ? GraphSchema.entity_type(object) : :ScalarStatement

        context.graph.connection.transaction(requires_new: true) do
          ref = context.insert_node(type, properties: properties(statement), attrs: @node_attrs)
          connect(context, ref, GraphSchema.subject_edge(definition), statement.subject)
          connect(context, ref, GraphSchema.object_edge(object), statement.value) if object
          statement.qualifiers.each_with_index do |pair, index|
            next unless pair.value.is_a?(Ref)

            connect(context, ref, :QUALIFIER, pair.value, qualifier: pair.property.to_s, position: index)
          end
          ref
        end
      end

      def find(context, ref, vocabulary:)
        node = context.match.node(:s, :Statement, ref:).first&.fetch(:s)
        return unless node

        definition = vocabulary.definition_for(node[:property_id].to_sym, version: node[:definition_version])
        subject = endpoint(context, ref, GraphSchema.subject_edge(definition))
        return unless subject

        value = main_value(context, node, definition)
        return unless value

        qualifiers = read_qualifiers(context, node, definition)
        return unless qualifiers

        statement = definition.build(subject:, value:, qualifiers:)
        return unless properties(statement) == node.properties

        Record.new(ref, statement)
      rescue ValidationError
        # A malformed or unrecognized representation cannot yield a partial statement.
        nil
      end

      private

      def properties(statement)
        props = {
          property_id: statement.property.to_s, definition_version: statement.definition_version,
          qualifier_names: statement.qualifiers.map { |q| q.property.to_s },
          qualifier_values: statement.qualifiers.map { |q| q.value.is_a?(Ref) ? "" : Codec.dump(q.value) }
        }
        value = statement.value
        return props if value.is_a?(Ref)

        props[:scalar] = Codec.dump(value)
        if value.is_a?(Quantity)
          props.merge!(amount: value.amount, lower_bound: value.min, upper_bound: value.max,
                       unit: value.unit&.to_s, approximate: value.approximate?)
        end
        props.compact
      end

      def connect(context, ref, type, target, **properties)
        context.insert_edge(type, from: ref, to: target, properties:, attrs: @edge_attrs)
      end

      def endpoint(context, ref, type)
        rows = context.match.node(:s, :Statement, ref:).out(type, :target).return(:target).to_a
        rows.first.fetch(:target).ref if rows.one?
      end

      def main_value(context, node, definition)
        if node.label?(:ScalarStatement)
          value = Codec.load(node[:scalar])
          return value unless value.is_a?(Ref)
        elsif node.label?(:EntityStatement)
          label = GraphSchema.object_label(definition)
          return unless label && node.label?(GraphSchema.entity_type(label))

          endpoint(context, node.ref, GraphSchema.object_edge(label))
        end
      end

      # A blank slot requires a visible graph link. An actual empty string
      # has a nonempty typed encoding and cannot be mistaken for a link.
      def read_qualifiers(context, node, definition)
        names = node[:qualifier_names]
        slots = node[:qualifier_values]
        return unless names.size == slots.size

        values = slots.map { |slot| Codec.load(slot) unless slot.empty? }
        if definition.qualifiers.value?(:concept)
          links = context.match.node(:s, :Statement, ref: node.ref)
                         .out(:QUALIFIER, :target, edge: :link).return(:link, :target).to_a
          links.each do |row|
            link = row.fetch(:link)
            index = link[:position]
            return unless index.between?(0, slots.size - 1) && slots[index].empty? && values[index].nil?
            return unless link[:qualifier] == names[index]

            values[index] = row.fetch(:target).ref
          end
        end
        return if values.any?(&:nil?)

        names.each_with_index.map { |name, index| PropertyValue.new(name.to_sym, values[index]) }
      end
    end
  end
end
