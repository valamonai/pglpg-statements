# frozen_string_literal: true

require_relative "incident"

module PostgreSQLExample
  class Database < ActiveRecord::Base
    self.abstract_class = true
  end

  # A small tenant policy for this example. The host determines the viewer.
  Viewer = Data.define(:tenant_id, :importer)

  module Policy
    def self.node(table, viewer) = table[:tenant_id].eq(viewer.tenant_id)
    def self.edge(table, viewer) = table[:tenant_id].eq(viewer.tenant_id)

    def self.authorize?(request)
      return false unless request.attrs[:tenant_id] == request.viewer.tenant_id
      return true unless request.properties.key?(:identity_domain)

      request.properties[:identity_domain] == request.viewer.tenant_id.to_s
    end
  end

  Vocabulary = IncidentExample::Vocabulary
  Graph = Pglpg::Graph.define(:statement_example, visibility: Policy, write_policy: Policy,
                              connection_class: Database, trusted_writer_allowed: ->(ctx) { ctx.viewer.importer }) do
    column :tenant_id, :integer, null: false
    node :Incident
    node :Location
    node :Concept
    node :Document
    Vocabulary.declare_on(self)
  end

  def self.run(url)
    Database.establish_connection(url)
    Database.transaction do
      Graph.storage.create!
      context = Graph.for(viewer: Viewer.new(7, true))
      attrs = { tenant_id: context.viewer.tenant_id }
      incident = context.insert_node(:Incident, attrs:)
      city = context.insert_node(:Location, attrs:)
      population = context.insert_node(:Concept, attrs:)
      storage = Pglpg::Statements::GraphStorage.new(domain: context.viewer.tenant_id.to_s,
                                                    node_attrs: attrs, edge_attrs: attrs)
      session = Vocabulary.for(context, storage:)

      place = session.build(subject: incident, property: :occurred_at, value: city)
      injuries = session.build(subject: incident, property: :injured_count, value: 5, qualifiers: { population: })
      [place, injuries].each do |statement|
        ref = session.reify(statement)
        restored = session.find(ref)
        raise "statement did not round-trip" unless restored&.statement == statement

        canonical = session.find_or_create(statement)
        raise "reused an independent occurrence" if ref == canonical
        raise "retry created a duplicate" unless session.find_or_create(statement) == canonical
        raise "canonical value changed" unless session.find(canonical)&.statement == statement

        puts "#{restored.statement.property} has occurrence #{ref} and canonical ref #{canonical}"
      end

      # Discovery is available to a reader before any citation exists.
      reader = Vocabulary.for(Graph.for(viewer: Viewer.new(7, false)), storage:)
      places = reader.query(:occurred_at).where(subject: incident)
      raise "unexpected location" unless places.first.statement.value == city

      counts = reader.query(:injured_count).where(amount: Pglpg.gt(3), qualifiers: { population: })
      raise "missing count" unless counts.count == 2 && counts.order(amount: :desc).first.statement == injuries

      puts "Found #{counts.count} visible injury statements for this population"

      # This standalone example leaves no tables or records behind.
      raise ActiveRecord::Rollback
    end
  ensure
    Database.remove_connection
  end
end

PostgreSQLExample.run(ENV.fetch("PGLPG_STATEMENTS_DATABASE_URL")) if $PROGRAM_NAME == __FILE__
