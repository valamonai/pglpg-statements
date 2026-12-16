# frozen_string_literal: true

module Pglpg
  module Statements
    # Only canonical subtypes participate in this key. The unique index elects
    # the writer of both the statement and its links, across all connections.
    module CanonicalStorage
      def find_or_create(context, statement, definition:)
        writer = context.trusted_writer
        identity = Identity.new(definition, statement, @domain).identity_key
        key = identity_properties(identity)
        type = GraphSchema.canonical_type(node_type(statement, definition))
        props = properties(statement).merge(key)

        context.graph.connection.transaction(requires_new: true) do
          node = context.find_node(:CanonicalStatement, **key)
          created = insert_canonical(writer, type, props) unless node
          if created
            connect(context, created, statement, definition)
            node = context.find(created)
          elsif !node
            node = context.find_node(:CanonicalStatement, **key)
          end

          # Rebuild from visible edges even on a hit. Never overwrite an
          # existing payload or reconnect a missing or different endpoint.
          raise WriteRejected unless node&.label?(type)
          raise WriteRejected unless reconstruct(context, node, definition, expected_identity: identity)

          authorize_reuse!(context, node.ref, type, props, statement, definition) unless created
          node.ref
        end
      end

      private

      def identity_properties(identity)
        { identity_domain: @domain.to_s, identity_version: identity.version, identity_digest: identity.digest }
      end

      # pglpg masks unique violations and policy refusals alike. Only retry the
      # node lookup. A rejected edge must abort the whole operation.
      def insert_canonical(writer, type, props)
        writer.insert_node(type, properties: props, attrs: @node_attrs)
      rescue WriteRejected
        nil
      end

      # A readable node does not imply permission to submit this statement.
      # Check the same public insert policy for a hit, without touching the row.
      def authorize_reuse!(context, ref, type, props, statement, definition)
        check_insert!(context, type, props, @node_attrs)
        each_link(statement, definition) do |edge, target, properties|
          check_insert!(context, edge, properties, @edge_attrs, from: ref, to: target)
        end
      end

      def check_insert!(context, type, properties, attrs, from: nil, to: nil)
        request = WriteRequest.new(viewer: context.viewer, operation: from ? :insert_edge : :insert_node,
                                   type:, target: nil, from:, to:, key: nil, properties: properties.freeze,
                                   attrs: attrs.transform_keys(&:to_sym).freeze, trusted: from.nil?,
                                   validity: {}.freeze, validity_supplied: { valid_from: false, valid_to: false }.freeze)
        raise WriteRejected unless context.graph.write_policy.authorize?(request) == true
      end
    end
    private_constant :CanonicalStorage
  end
end
