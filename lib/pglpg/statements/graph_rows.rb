# frozen_string_literal: true

module Pglpg
  module Statements
    # pglpg 0.5 has no optional MATCH. Read the required pattern and each
    # additional role in the same statement order, using bounded pages. This
    # preserves statements without qualifiers and avoids a query per result.
    class GraphRows
      def initialize(context, definition, state)
        @context = context
        @definition = definition
        @state = state
        @subject = GraphSchema.subject_edge(definition)
        label = GraphSchema.object_label(definition)
        @object = GraphSchema.object_edge(label) if label
      end

      def each(&block)
        connection = @context.graph.connection
        return read(&block) if connection.transaction_open?

        connection.transaction(isolation: :repeatable_read) { read(&block) }
      end

      private

      def read
        type, ref, qualifier = anchor
        base = pattern(type, ref, qualifier)
        primary = Pages.new(base.return(:s, :link, :target))
        roles = []
        roles << @object if @object
        roles << :QUALIFIER if @definition.qualifiers.value?(:concept)
        roles << @subject if ref
        others = roles.to_h do |role|
          branch = base.out(role, :other, from: :s, edge: :relation).return(:s, :relation, :other)
          [role, Pages.new(branch.distinct)]
        end

        while (node = primary.node)
          links = others.transform_values do |pages|
            pages.take(node.ref).map { |row| { target: row[:other], link: row[:relation] } }
          end
          # A repeated hop of the same edge type excludes its bound edge.
          # Include the bound rows and deduplicate by edge, never by target.
          links[type] = (primary.take(node.ref) + links.fetch(type, [])).uniq { |row| row[:link].ref }
          yield node, links
        end
      end

      # Only the start node accepts ref:. Prefer the subject, then the
      # object or a qualifier. Check all filters on the complete record.
      def anchor
        return [@subject, @state.subjects.first] unless @state.subjects.empty?

        object = @state.values.find { |v| v.is_a?(Ref) }
        return [@object, object] if object

        pair = @state.qualifiers.find { |p| p.value.is_a?(Ref) }
        pair ? [:QUALIFIER, pair.value, pair.property] : [@subject]
      end

      def pattern(type, ref, qualifier)
        label = @object ? :Statement : :ScalarStatement
        props = { property_id: @definition.id.to_s, definition_version: @definition.version }
        query = if ref
                  @context.match.node(:target, ref: ref).in(type, :s, label, edge: :link, **props)
                else
                  @context.match.node(:s, label, **props).out(type, :target, edge: :link)
                end
        query = query.where(link: { qualifier: qualifier.to_s }) if qualifier
        @state.amounts.each { |amount| query = query.where(s: { amount: amount }) }
        @state.values.each do |value|
          if value.is_a?(Quantity) && @definition.conversions.empty?
            # Encoded literals can differ for the same exact amount.
            query = query.where(s: { amount: value.amount })
          elsif !@object && (@definition.datatype == :boolean || value.is_a?(String) || Values.special?(value))
            query = query.where(s: { scalar: Codec.dump(value) })
          end
        end
        @state.direction ? query.order(s: { amount: @state.direction }) : query
      end

      # Each secondary pattern is a subset of the primary statement stream.
      # Drain a whole group even when the statement spans several SQL pages.
      class Pages
        def initialize(pattern)
          @pattern = pattern
          @size = [Pglpg.configuration.max_rows, 128].min
          @offset = 0
          @rows = []
          @done = false
        end

        def node
          if @rows.empty? && !@done
            @rows = @pattern.limit(@size).offset(@offset).to_a
            @done = @rows.size < @size
            @offset += @rows.size
          end
          @rows.first&.fetch(:s)
        end

        def take(ref)
          rows = []
          rows << @rows.shift while node&.ref == ref
          rows
        end
      end
      private_constant :Pages
    end
    private_constant :GraphRows
  end
end
