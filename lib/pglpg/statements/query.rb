# frozen_string_literal: true

module Pglpg
  module Statements
    # A lazy query for a single, versioned property. SQL-facing filters go
    # through context.match. Exact value comparisons use the identity codec.
    class Query
      include Enumerable

      State = Data.define(:subjects, :values, :amounts, :qualifiers, :direction, :limit, :offset)
      EMPTY = State.new([].freeze, [].freeze, [].freeze, [].freeze, nil, nil, 0)
      OMITTED = Object.new.freeze
      private_constant :State, :EMPTY, :OMITTED

      def initialize(context, definition, state = EMPTY, &restore)
        @context = context
        @definition = definition
        @state = state
        @restore = restore
        freeze
      end

      def where(subject: OMITTED, value: OMITTED, amount: OMITTED, qualifiers: {})
        state = @state
        unless subject.equal?(OMITTED)
          Values.node!(subject, [:subject], graph: @context.graph.name)
          state = state.with(subjects: (state.subjects + [subject]).freeze)
        end
        unless value.equal?(OMITTED)
          snapshot = @definition.main_value(value, graph: @context.graph.name).value
          state = state.with(values: (state.values + [snapshot]).freeze)
        end
        unless amount.equal?(OMITTED)
          quantity!
          state = state.with(amounts: (state.amounts + [amount_condition(amount)]).freeze)
        end
        raise ArgumentError, "expected a qualifier hash" unless qualifiers.is_a?(Hash)

        pairs = qualifiers.map do |name, input|
          pair = @definition.qualifier_value(name, input)
          Values.node!(pair.value, [:qualifiers, name], graph: @context.graph.name) if pair.value.is_a?(Ref)
          pair
        end
        with(state.with(qualifiers: (state.qualifiers + pairs).freeze))
      end

      def order(amount:)
        quantity!
        raise ArgumentError, "expected :asc or :desc" unless %i[asc desc].include?(amount)

        with(@state.with(direction: amount))
      end

      def limit(n)
        raise ArgumentError, "expected a positive limit up to max_rows" unless n.is_a?(Integer) && n.between?(1, max_rows)

        with(@state.with(limit: n))
      end

      def offset(n)
        raise ArgumentError, "expected a non-negative offset" unless n.is_a?(Integer) && !n.negative?

        with(@state.with(offset: n))
      end

      def each(&block)
        return enum_for(:each) unless block

        to_a.each(&block)
      end

      def to_a
        records = []
        scan do |record|
          raise TooManyRows, "more than #{max_rows} visible statements; add a limit" if records.size >= max_rows

          records << record
        end
        records
      end

      def count(*args, &block)
        return super if block || !args.empty?

        scan { }
      end

      def first = limit(1).to_a.first
      def exists? = !first.nil?

      private

      def with(state) = self.class.new(@context, @definition, state, &@restore)
      def max_rows = Pglpg.configuration.max_rows

      def quantity!
        raise ArgumentError, "amount requires a quantity property" unless @definition.datatype == :quantity
      end

      def amount_condition(input)
        if input.is_a?(Condition)
          raise ArgumentError, "expected a numeric comparison" unless %i[gt gte lt lte ne].include?(input.op)

          number = input.value
        else
          number = input
        end
        unless number.is_a?(Integer) || (number.is_a?(BigDecimal) && number.finite?)
          raise ArgumentError, "expected an Integer or finite BigDecimal"
        end
        input
      end

      def scan
        skipped = 0
        count = 0
        GraphRows.new(@context, @definition, @state).each do |node, links|
          record = @restore.call(node, links)
          next unless record && matches?(record.statement)

          if skipped < @state.offset
            skipped += 1
            next
          end
          yield record
          count += 1
          break if count == @state.limit
        end
        count
      end

      def matches?(statement)
        return false unless @state.subjects.all? { |ref| statement.subject == ref }

        @state.values.each do |value|
          return false unless equal_value?(statement.value, value, @definition)
        end

        @state.qualifiers.all? do |pair|
          statement.qualifiers.any? do |actual|
            pair.property == actual.property && equal_value?(pair.value, actual.value)
          end
        end
      end

      def equal_value?(left, right, definition = nil)
        NormalizedValue.encode(left, definition) == NormalizedValue.encode(right, definition)
      end
    end
  end
end
