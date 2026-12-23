# frozen_string_literal: true

require "pglpg/statements"

module GraphFixture
  # No connection on ActiveRecord::Base. The adapter must use this graph's
  # connection, including when the caller rescues inside an outer transaction.
  class Database < ActiveRecord::Base
    self.abstract_class = true
  end

  Viewer = Data.define(:level, :reject_position)
  module Policy
    def self.node(table, viewer) = table[:classification].lteq(viewer.level)
    def self.edge(table, viewer) = table[:classification].lteq(viewer.level)

    def self.authorize?(request)
      return false if request.attrs.fetch(:classification, 1) > request.viewer.level
      return true unless request.type == :QUALIFIER && request.viewer.reject_position

      request.properties[:position] != request.viewer.reject_position
    end
  end

  Vocabulary = Pglpg::Statements.define do
    property :verified do
      subject :Incident
      datatype :boolean
      qualifier :reviewed, :boolean
      qualifier :population, :concept
    end
    property :related do
      subject :Incident
      object :Incident, symmetric: true
    end
    property :occurred_at do
      subject :Incident
      object :Location
    end
    property :injured_count do
      subject :Incident
      datatype :quantity, integer: true, minimum: 0
      unit :person
      qualifier :population, :concept
      qualifier :as_of, :datetime
      qualifier :note, :string
    end
    property :distance do
      subject :Incident
      datatype :quantity
      unit :m, conversions: { km: 1000 }
    end
    property :cites do
      subject :Document
      object :Statement
    end
    property :annotation do
      subject :Statement
      datatype :string
    end
    property :category do
      subject :Incident
      datatype :concept
    end
    property :category, version: 2 do
      subject :Document
      object :Location
    end
    property :recorded, version: 1 do
      subject :Document
      datatype :date
    end
    property :recorded, version: 2 do
      subject :Document
      datatype :datetime
    end
    property :position do
      subject :Incident
      datatype :coordinates
    end
  end

  Graph = Pglpg::Graph.define(:statement_test, connection_class: Database, visibility: Policy, write_policy: Policy,
                              trusted_writer_allowed: ->(ctx) { ctx.viewer.level >= 2 }) do
    column :classification, :integer, null: false, default: 1
    node :Incident
    node :Location, abstract: true
    node :City, extends: :Location
    node :Concept
    node :Document
    Vocabulary.declare_on(self)
  end
end

RSpec.shared_context "statement graph" do
  before(:context) do
    url = ENV["PGLPG_STATEMENTS_DATABASE_URL"]
    skip "set PGLPG_STATEMENTS_DATABASE_URL to run PostgreSQL examples" if url.to_s.empty?
    GraphFixture::Database.establish_connection(url)
  end

  after(:context) do
    GraphFixture::Database.remove_connection if GraphFixture::Database.connected?
  end

  around do |example|
    if example.metadata[:concurrent]
      # Separate connections need committed tables and endpoints. Only clean
      # up when this example successfully created the tables itself.
      GraphFixture::Graph.storage.create!
      begin
        example.run
      ensure
        GraphFixture::Graph.storage.drop!
      end
    else
      GraphFixture::Database.transaction do
        GraphFixture::Graph.storage.create!
        example.run
        raise ActiveRecord::Rollback
      end
    end
  end

  let(:graph) { GraphFixture::Graph }
  let(:vocabulary) { GraphFixture::Vocabulary }
  let(:values) { Pglpg::Statements::Values }
  let(:context) { graph.for(viewer: GraphFixture::Viewer.new(3, nil)) }
  let(:reader) { graph.for(viewer: GraphFixture::Viewer.new(1, nil)) }
  let(:store) { vocabulary.for(context, storage: :graph) }
  let(:restricted) { vocabulary.for(reader, storage: :graph) }
  let(:incident) { context.insert_node(:Incident) }
  let(:city) { context.insert_node(:City) }
  let(:document) { context.insert_node(:Document) }
  let(:population) { context.insert_node(:Concept) }
  let(:location) { store.build(subject: incident, property: :occurred_at, value: city) }
  let(:count) { store.build(subject: incident, property: :injured_count, value: 5) }

  def outgoing(ref, edge)
    context.match.node(:s, :Statement, ref:).out(edge, :target, edge: :link).return(:target, :link).to_a
  end
end
