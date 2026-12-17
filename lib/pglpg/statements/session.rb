# frozen_string_literal: true

module Pglpg
  module Statements
    class StorageRequired < StandardError; end

    # Binding a vocabulary to a viewer never opens a connection. The host
    # adapter owns authorization, label checks, durability and atomic reuse.
    class Session
      def initialize(vocabulary, context, storage)
        unless context.is_a?(Context)
          raise ValidationError.new(:invalid_context, [:context], "expected a pglpg context")
        end

        @vocabulary = vocabulary
        @context = context
        @storage = storage
        freeze
      end

      def build(**attributes)
        statement = @vocabulary.build(**attributes)
        check_graph!(statement.subject, :subject)
        statement
      end

      def query(property, definition_version: nil)
        require_storage!(:query)
        options = definition_version.nil? ? {} : { version: definition_version }
        definition = @vocabulary.definition_for(property, **options)
        @storage.query(@context, definition:)
      end

      def find(ref)
        require_storage!(:find)
        check_graph!(ref, :ref)
        @storage.find(@context, ref, vocabulary: @vocabulary)
      end

      def reify(statement) = write(:reify, statement)
      def find_or_create(statement) = write(:find_or_create, statement)

      private

      def require_storage!(operation)
        raise StorageRequired, "provide storage: when binding the vocabulary" unless @storage
        raise StorageRequired, "storage does not implement #{operation}" unless @storage.respond_to?(operation)
      end

      def write(operation, statement)
        require_storage!(operation)
        unless statement.is_a?(Statement)
          raise ValidationError.new(:invalid_statement, [:statement], "expected a statement")
        end

        definition = @vocabulary.definition_for(statement.property, version: statement.definition_version)
        check_graph!(statement.subject, :subject)
        checked = definition.build(subject: statement.subject, value: statement.value, qualifiers: statement.qualifiers)
        unless checked == statement
          raise ValidationError.new(:statement_mismatch, [:statement], "statement does not match this vocabulary")
        end

        ref = @storage.public_send(operation, @context, checked, definition:)
        check_graph!(ref, :ref)
      end

      def check_graph!(ref, field)
        return ref if ref.is_a?(Ref) && ref.node? && ref.graph == @context.graph.name

        raise ValidationError.new(:invalid_ref, [field], "expected a node reference in the bound graph")
      end
    end
  end
end
