# frozen_string_literal: true

module Pglpg
  module Statements
    class StorageRequired < StandardError; end

    # Binding a vocabulary to a viewer never opens a connection. The host
    # adapter owns authorization, label checks, durability and atomic reuse.
    class Session
      def initialize(vocabulary, context, storage)
        raise ArgumentError, "expected a pglpg context" unless context.is_a?(Context)

        @vocabulary = vocabulary
        @context = context
        @storage = storage
        freeze
      end

      def build(**attributes)
        statement = @vocabulary.build(**attributes)
        check_graph!(statement.subject)
        statement
      end

      def reify(statement) = write(:reify, statement)
      def find_or_create(statement) = write(:find_or_create, statement)

      private

      def write(operation, statement)
        raise StorageRequired, "provide storage: when binding the vocabulary" unless @storage
        raise ArgumentError, "expected a statement" unless statement.is_a?(Statement)

        checked = build(subject: statement.subject, property: statement.property,
                        value: statement.value, qualifiers: statement.qualifiers)
        raise ArgumentError, "statement does not match this vocabulary" unless checked == statement

        definition = @vocabulary.definition_for(checked.property)
        ref = @storage.public_send(operation, @context, checked, definition:)
        check_graph!(ref)
        ref
      end

      def check_graph!(ref)
        return if ref.is_a?(Ref) && ref.node? && ref.graph == @context.graph.name

        raise ArgumentError, "expected a node reference in the bound graph"
      end
    end
  end
end
