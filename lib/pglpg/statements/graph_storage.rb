# frozen_string_literal: true

module Pglpg
  module Statements
    Record = Data.define(:ref, :statement)

    # Every call goes through the session's viewer-bound pglpg context.
    class GraphStorage
      include CanonicalStorage

      def initialize(node_attrs: {}, edge_attrs: {}, domain: nil)
        @domain = Identity.domain_name(domain)
        @node_attrs = node_attrs.dup.freeze
        @edge_attrs = edge_attrs.dup.freeze
        freeze
      end

      def reify(context, statement, definition:)
        context.graph.connection.transaction(requires_new: true) do
          ref = context.insert_node(node_type(statement, definition), properties: properties(statement), attrs: @node_attrs)
          connect(context, ref, statement, definition)
          ref
        end
      end

      # A bounded fast path for new, unqualified scalar statements. A key
      # collision rolls back all siblings before the caller tries normal reuse.
      def insert_scalar_batch(context, statements, vocabulary:)
        raise ArgumentError unless statements.is_a?(Array) && statements.size.between?(1, 100)

        rows = statements.map do |statement|
          definition = vocabulary.definition_for(statement.property, version: statement.definition_version)
          raise ArgumentError unless statement.qualifiers.empty? && !statement.value.is_a?(Ref)

          identity = Identity.new(definition, statement, @domain).identity_key
          props = properties(statement).merge(identity_properties(identity))
          [definition, identity, { type: :CanonicalScalarStatement, properties: props, attrs: @node_attrs }]
        end
        context.graph.connection.transaction(requires_new: true) do
          refs = context.trusted_writer.insert_nodes(rows.map(&:last))
          edges = refs.each_with_index.map do |ref, i|
            { type: GraphSchema.subject_edge(rows[i].first), from: ref, to: statements[i].subject, attrs: @edge_attrs }
          end
          context.insert_edges(edges)
          verify_scalar_batch(context, refs, edges, rows, statements)
          refs
        end
      end

      def query(context, definition:)
        Query.new(context, definition) do |node, links|
          statement = reconstruct(context, node, definition, links:)
          Record.new(node.ref, statement) if statement
        end
      end

      def find(context, ref, vocabulary:)
        node = context.match.node(:s, :Statement, ref:).first&.fetch(:s)
        return unless node

        definition = vocabulary.definition_for(node[:property_id].to_sym, version: node[:definition_version])
        statement = reconstruct(context, node, definition)
        return unless statement

        Record.new(ref, statement)
      rescue ValidationError
        nil
      end

      # The caller supplies a viewer-bound context and a consistent snapshot.
      # Missing, malformed and noncanonical nodes are omitted from the result.
      def find_canonical_many(context, refs, vocabulary:)
        records = {}
        refs.uniq.each_slice([128, Pglpg.configuration.max_rows].min) do |batch|
          definitions = {}
          nodes = context.match.node_refs(:s, batch).return(:s).limit(batch.size).to_a.filter_map do |row|
            node = row.fetch(:s)
            next unless node.label?(:CanonicalStatement)

            definitions[node.ref] = vocabulary.definition_for(node[:property_id].to_sym, version: node[:definition_version])
            node
          rescue ValidationError
            nil
          end

          refs_by_role = Hash.new { |groups, key| groups[key] = [] }
          definitions.each do |ref, definition|
            refs_by_role[GraphSchema.subject_edge(definition)] << ref
            object = GraphSchema.object_label(definition)
            refs_by_role[GraphSchema.object_edge(object)] << ref if object
            refs_by_role[:QUALIFIER] << ref if definition.qualifiers.value?(:concept)
          end
          links = refs_by_role.to_h { |role, starts| [role, read_links(context, role, starts)] }
          nodes.each do |node|
            paths = links.transform_values { |by_ref| by_ref.fetch(node.ref, []) }
            statement = reconstruct(context, node, definitions.fetch(node.ref), links: paths)
            records[node.ref] = Record.new(node.ref, statement) if statement
          end
        end
        records
      end

      private

      def read_links(context, role, refs)
        query = context.match.node_refs(:s, refs).out(role, :target, edge: :link).return(:s, :link, :target)
        paths = Hash.new { |groups, ref| groups[ref] = [] }
        limit = [128, Pglpg.configuration.max_rows].min
        offset = 0
        loop do
          rows = query.limit(limit).offset(offset).to_a
          rows.each { |row| paths[row.fetch(:s).ref] << row.slice(:link, :target) }
          break if rows.size < limit

          offset += limit
        end
        paths
      end


      def verify_scalar_batch(context, refs, edges, rows, statements)
        positions = refs.each_with_index.to_h
        edges.group_by { |edge| edge.fetch(:type) }.each do |type, group|
          starts = group.map { |edge| edge.fetch(:from) }
          matches = context.match.node_refs(:s, starts).out(type, :target, edge: :link)
                           .return(:s, :link, :target).to_a
          raise WriteRejected unless matches.size == starts.size

          found = matches.group_by { |row| row.fetch(:s).ref }
          starts.each do |ref|
            links = found[ref]
            raise WriteRejected unless links&.one?

            i = positions.fetch(ref)
            definition, identity, = rows[i]
            node = links.first.fetch(:s)
            raise WriteRejected unless node.label?(:CanonicalScalarStatement)

            actual = reconstruct(context, node, definition, expected_identity: identity, links: { type => links, QUALIFIER: [] })
            raise WriteRejected unless actual == statements[i]
          end
        end
      end

      def node_type(statement, definition)
        return :ScalarStatement unless statement.value.is_a?(Ref)

        GraphSchema.entity_type(GraphSchema.object_label(definition))
      end

      def reconstruct(context, node, definition, expected_identity: nil, links: nil)
        return unless node[:property_id] == definition.id.to_s && node[:definition_version] == definition.version

        links ||= Hash.new do |_, type|
          context.match.node(:s, :Statement, ref: node.ref)
                 .out(type, :target, edge: :link).return(:link, :target).to_a
        end
        subject = endpoint(links[GraphSchema.subject_edge(definition)])
        return unless subject

        value = main_value(node, definition, links)
        return if value.nil?

        qualifiers = read_qualifiers(node, definition, links)
        return unless qualifiers

        statement = definition.build(subject:, value:, qualifiers:)
        return unless statement.subject == subject # Reject reversed stored links on symmetric properties.

        expected = properties(statement)
        if node.label?(:CanonicalStatement)
          identity = Identity.new(definition, statement, @domain).identity_key
          return if expected_identity && identity != expected_identity

          expected.merge!(identity_properties(identity))
        end
        statement if expected == node.properties
      rescue ValidationError
        # A malformed or unrecognized representation cannot yield a partial statement.
        nil
      end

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

      def each_link(statement, definition)
        yield GraphSchema.subject_edge(definition), statement.subject, {}
        if statement.value.is_a?(Ref)
          yield GraphSchema.object_edge(GraphSchema.object_label(definition)), statement.value, {}
        end
        statement.qualifiers.each_with_index do |pair, index|
          next unless pair.value.is_a?(Ref)

          yield :QUALIFIER, pair.value, { qualifier: pair.property.to_s, position: index }
        end
      end

      def connect(context, ref, statement, definition)
        each_link(statement, definition) do |type, target, props|
          context.insert_edge(type, from: ref, to: target, properties: props, attrs: @edge_attrs)
        end
      end

      def endpoint(rows)
        rows.first.fetch(:target).ref if rows.one?
      end

      def main_value(node, definition, links)
        if node.label?(:ScalarStatement)
          value = Codec.load(node[:scalar])
          return value unless value.is_a?(Ref)
        elsif node.label?(:EntityStatement)
          label = GraphSchema.object_label(definition)
          return unless label && node.label?(GraphSchema.entity_type(label))

          endpoint(links[GraphSchema.object_edge(label)])
        end
      end

      # A blank slot requires a visible graph link. An actual empty string
      # has a nonempty typed encoding and cannot be mistaken for a link.
      def read_qualifiers(node, definition, links)
        names = node[:qualifier_names]
        slots = node[:qualifier_values]
        return unless names.size == slots.size

        values = slots.map { |slot| Codec.load(slot) unless slot.empty? }
        if definition.qualifiers.value?(:concept)
          links[:QUALIFIER].each do |row|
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
