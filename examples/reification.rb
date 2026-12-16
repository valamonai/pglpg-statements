# frozen_string_literal: true

require_relative "incident"

module IncidentExample
  # Single-viewer fixture. Check visibility before looking up a canonical
  # key. No PostgreSQL writes or concurrency guarantees are provided.
  class ExampleStorage
    def initialize(context)
      @context = context
      @labels = { Incident => :Incident, CedarHill => :Location, Document => :Document }
      @canonical = {}
      @statements = {}
    end

    def reify(context, statement, definition:)
      validate!(context, statement, definition)
      allocate_node(statement)
    end

    def find_or_create(context, statement, definition:)
      validate!(context, statement, definition)
      key = Vocabulary.identity_key(statement)
      @canonical[key] ||= allocate_node(statement)
    end

    private

    def validate!(context, statement, definition)
      raise ArgumentError, "unexpected viewer context" unless context.equal?(@context)
      unless @labels[statement.subject] == definition.subject
        raise Pglpg::Statements::ValidationError.new(:invalid_ref, [:subject], "invalid subject")
      end
      if definition.object && !Pglpg::Statements::Values.special?(statement.value) && @labels[statement.value] != definition.object
        raise Pglpg::Statements::ValidationError.new(:invalid_ref, [:value], "invalid object")
      end
      statement.qualifiers.each_with_index do |pair, index|
        next unless pair.value.is_a?(Pglpg::Ref) && !@labels.key?(pair.value)

        path = [:qualifiers, index, pair.property]
        raise Pglpg::Statements::ValidationError.new(:invalid_ref, path, "invalid qualifier")
      end
    end

    def allocate_node(statement)
      ref = @context.graph.ref(:node, @labels.size + 1)
      @labels[ref] = :Statement
      @statements[ref] = statement
      ref
    end
  end

  Context = Graph.for(viewer: :reader)
  Statements = Vocabulary.for(Context, storage: ExampleStorage.new(Context))
  CountRef = Statements.find_or_create(Injuries)
  SeparateRef = Statements.reify(Injuries)
  AboutCount = Statements.build(subject: CountRef, property: :described_by, value: Document)
  AboutDocument = Statements.build(subject: Document, property: :discusses, value: CountRef)
end

if $PROGRAM_NAME == __FILE__
  include IncidentExample
  puts "Canonical count: #{CountRef}"
  puts "Separate occurrence: #{SeparateRef}"
  puts "Statement as subject: #{Statements.reify(AboutCount)}"
  puts "Statement as object: #{Statements.reify(AboutDocument)}"
end
