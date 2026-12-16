# frozen_string_literal: true

require "pglpg/statements"

module IncidentExample
  Vocabulary = Pglpg::Statements.define do
    property :occurred_at do
      subject :Incident
      object :Location
      label en: "Occurred at", fa: "محل وقوع"
    end

    property :injured_count do
      subject :Incident
      datatype :quantity, integer: true, minimum: 0
      unit :person
      qualifier :population, :concept
      qualifier :as_of, :datetime
      label en: "People injured"
    end

    property :described_by do
      subject :Statement
      object :Document
    end

    property :discusses do
      subject :Document
      object :Statement
    end
  end

  Graph = Pglpg::Graph.define(:incidents) do
    node :Incident
    node :Location
    node :Document
    node :Statement
  end

  Incident = Graph.ref(:node, 1)
  CedarHill = Graph.ref(:node, 2)
  Document = Graph.ref(:node, 3)
  Place = Vocabulary.build(subject: Incident, property: :occurred_at, value: CedarHill)
  Injuries = Vocabulary.build(subject: Incident, property: :injured_count, value: 5)
end

if $PROGRAM_NAME == __FILE__
  puts "Cedar Hill: #{IncidentExample::Place.value}"
  puts "People injured: #{IncidentExample::Injuries.value.amount}"
end
