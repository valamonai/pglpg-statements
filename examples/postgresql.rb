# frozen_string_literal: true

require_relative "incident"

module PostgreSQLExample
  class Database < ActiveRecord::Base
    self.abstract_class = true
  end

  # A small tenant policy for this example. The host determines the viewer.
  module Policy
    def self.node(table, viewer) = table[:tenant_id].eq(viewer)
    def self.edge(table, viewer) = table[:tenant_id].eq(viewer)
    def self.authorize?(request) = request.attrs[:tenant_id] == request.viewer
  end

  Vocabulary = IncidentExample::Vocabulary
  Graph = Pglpg::Graph.define(:statement_example, visibility: Policy, write_policy: Policy,
                                                   connection_class: Database) do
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
      context = Graph.for(viewer: 7)
      attrs = { tenant_id: 7 }
      incident = context.insert_node(:Incident, attrs:)
      city = context.insert_node(:Location, attrs:)
      population = context.insert_node(:Concept, attrs:)
      storage = Pglpg::Statements::GraphStorage.new(node_attrs: attrs, edge_attrs: attrs)
      session = Vocabulary.for(context, storage:)

      place = session.build(subject: incident, property: :occurred_at, value: city)
      injuries = session.build(subject: incident, property: :injured_count, value: 5, qualifiers: { population: })
      [place, injuries].each do |statement|
        ref = session.reify(statement)
        restored = session.find(ref)
        raise "statement did not round-trip" unless restored&.statement == statement

        puts "#{ref} records #{restored.statement.property}"
      end

      # This standalone example leaves no tables or records behind.
      raise ActiveRecord::Rollback
    end
  ensure
    Database.remove_connection
  end
end

PostgreSQLExample.run(ENV.fetch("PGLPG_STATEMENTS_DATABASE_URL")) if $PROGRAM_NAME == __FILE__
