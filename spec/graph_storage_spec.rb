# frozen_string_literal: true

require_relative "support/graph_fixture"

RSpec.describe Pglpg::Statements::GraphStorage do
  include_context "statement graph"

  def round_trip(statement)
    ref = store.reify(statement)
    expect(ref).to be_a(Pglpg::Ref)
    expect(ref).to be_node
    record = store.find(ref)
    expect(record.ref).to eq(ref)
    expect(record.statement).to eql(statement)
    expect(record).to be_frozen
    ref
  end

  it "uses typed subject and object edges and permits a separate citation target" do
    ref = round_trip(location)
    expect(context.find(ref)).to be_label(:EntityStatement)
    expect(context.find(ref)[:scalar]).to be_nil
    expect(outgoing(ref, :SUBJECT_Incident).map { |r| r[:target].ref }).to eq([incident])
    expect(outgoing(ref, :OBJECT_Location).map { |r| r[:target].ref }).to eq([city])
    expect(context.match.node(:n).count).to eq(3)
    citation = round_trip(store.build(subject: document, property: :cites, value: ref))
    round_trip(store.build(subject: citation, property: :annotation, value: "Page 15"))
  end

  it "stores the typed amount on the statement without a numeric node or object edge" do
    ref = round_trip(count)
    expect(context.match.node(:n).count).to eq(2)
    expect(context.find(ref)).to be_label(:ScalarStatement)
    expect(context.find(ref)[:amount]).to eq(5)
    expect(context.find(ref)[:unit]).to eq("person")
    expect(context.match.node(:s, :ScalarStatement).where(s: { amount: Pglpg.gt(3) }).count).to eq(1)
    expect { context.insert_edge(:OBJECT_Location, from: ref, to: city) }.to raise_error(Pglpg::WriteRejected)
    expect(store.find(ref).statement).to eql(count)
  end

  it "preserves repeated links, ordered scalar qualifiers, empty strings and exact source values" do
    pair = vocabulary.property_value(:population, population)
    qualifiers = [pair, vocabulary.property_value(:note, ""), pair,
                  vocabulary.property_value(:as_of, Time.at(Rational(1, 3)).utc),
                  vocabulary.property_value(:population, values.unknown)]
    value = values.quantity("+5.00", min: 3, max: 7, approximate: true)
    ref = round_trip(store.build(**count.to_attributes, value:, qualifiers:))
    node = context.find(ref)
    expect([node[:lower_bound], node[:upper_bound], node[:approximate]]).to eq([3, 7, true])
    expect(outgoing(ref, :QUALIFIER).map { |r| r[:link][:position] }).to contain_exactly(0, 2)
    expect(outgoing(ref, :QUALIFIER).map { |r| r[:target].ref }).to eq([population, population])
  end

  it "preserves no value, unknown and one-sided bounds without fabricating endpoints" do
    [values.unknown, values.no_value].each do |marker|
      ref = round_trip(store.build(**location.to_attributes, value: marker))
      expect(context.find(ref)).to be_label(:ScalarStatement)
      expect(outgoing(ref, :OBJECT_Location)).to be_empty
    end
    ref = round_trip(store.build(**count.to_attributes, value: values.quantity(min: 5)))
    expect(context.find(ref)[:lower_bound]).to eq(5)
    expect(context.find(ref)[:amount]).to be_nil
  end

  it "uses the stored definition version and handles every scalar datatype" do
    day = values.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day, gregorian: Date.new(2026, 3, 21))
    round_trip(store.build(subject: document, property: :recorded, definition_version: 1, value: day))
    round_trip(store.build(subject: document, property: :recorded, value: Time.utc(2026, 3, 21)))
    round_trip(store.build(subject: incident, property: :position, value: values.coordinates("35.6892", "51.3890")))
    round_trip(store.build(subject: incident, property: :category, value: population, definition_version: 1))
    round_trip(store.build(subject: document, property: :category, value: city))
  end

  it "rolls back the statement, subject and first qualifier when a later qualifier is denied" do
    rejecting = graph.for(viewer: GraphFixture::Viewer.new(3, 1))
    session = vocabulary.for(rejecting, storage: :graph)
    pair = vocabulary.property_value(:population, population)
    candidate = session.build(**count.to_attributes, qualifiers: [pair, pair])
    expect { session.reify(candidate) }.to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:n).count).to eq(2)
    expect(context.match.node(:s, :Statement).count).to eq(0)
    expect(context.match.node(:s).out(:SUBJECT_Incident, :i).count).to eq(0)
    expect(context.match.node(:s).out(:QUALIFIER, :q).count).to eq(0)
    round_trip(count)
  end

  it "joins the caller transaction and respects a later outer rollback" do
    candidate = location
    ref = nil
    GraphFixture::Database.transaction(requires_new: true) do
      ref = round_trip(candidate)
      raise ActiveRecord::Rollback
    end
    expect(store.find(ref)).to be_nil
    expect(context.find(incident)).not_to be_nil
  end

  it "rejects wrong endpoint labels, missing refs and invisible endpoints without leaving nodes" do
    secret = context.insert_node(:City, attrs: { classification: 3 })
    [document, graph.ref(:node, 99_999_999), secret].each do |value|
      candidate = restricted.build(**location.to_attributes, value:)
      expect { restricted.reify(candidate) }.to raise_error(Pglpg::WriteRejected)
    end
    candidate = restricted.build(**count.to_attributes, subject: document)
    expect { restricted.reify(candidate) }.to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:s, :Statement).count).to eq(0)
  end

  it "returns nil for hidden subjects, objects, qualifiers and missing or unrelated nodes" do
    hidden_subject = context.insert_node(:Incident, attrs: { classification: 3 })
    hidden_object = context.insert_node(:City, attrs: { classification: 3 })
    hidden_concept = context.insert_node(:Concept, attrs: { classification: 3 })
    [store.build(**location.to_attributes, subject: hidden_subject),
     store.build(**location.to_attributes, value: hidden_object),
     store.build(**count.to_attributes, qualifiers: { population: hidden_concept })].each do |statement|
      expect(restricted.find(round_trip(statement))).to be_nil
    end
    expect(restricted.find(incident)).to be_nil
    expect(restricted.find(graph.ref(:node, 99_999_999))).to be_nil
  end

  it "applies host-supplied classification to the statement and all structural edges" do
    storage = described_class.new(node_attrs: { classification: 2 }, edge_attrs: { classification: 3 })
    session = vocabulary.for(context, storage:)
    ref = session.reify(store.build(**count.to_attributes, qualifiers: { population: population }))
    expect(context.find(ref).attrs[:classification]).to eq(2)
    %i[SUBJECT_Incident QUALIFIER].each do |edge|
      expect(outgoing(ref, edge).first[:link].attrs[:classification]).to eq(3)
    end
    expect(restricted.find(ref)).to be_nil
    middle = graph.for(viewer: GraphFixture::Viewer.new(2, nil))
    expect(middle.find(ref)).not_to be_nil
    expect(vocabulary.for(middle, storage: :graph).find(ref)).to be_nil
  end

  it "does not return a partial statement when a single qualifier edge is hidden" do
    ref = round_trip(store.build(**count.to_attributes, qualifiers: { population: population }))
    link = outgoing(ref, :QUALIFIER).first[:link].ref
    context.update_edge(link, attrs: { classification: 3 })
    expect(restricted.find(ref)).to be_nil
    expect(store.find(ref)).not_to be_nil
  end

  it "refuses mismatched, duplicated or missing qualifier positions" do
    candidate = store.build(**count.to_attributes, qualifiers: { population: population })
    ref = round_trip(candidate)
    context.insert_edge(:QUALIFIER, from: ref, to: population, properties: { qualifier: "population", position: 0 })
    expect(store.find(ref)).to be_nil

    ref = round_trip(candidate)
    context.update_edge(outgoing(ref, :QUALIFIER).first[:link].ref, properties: { qualifier: "other" })
    expect(store.find(ref)).to be_nil

    ref = round_trip(candidate)
    context.delete_edge(outgoing(ref, :QUALIFIER).first[:link].ref)
    expect(store.find(ref)).to be_nil
  end

  it "never reconstructs a hidden object or invisible subject edge" do
    ref = round_trip(location)
    context.update_edge(outgoing(ref, :OBJECT_Location).first[:link].ref, attrs: { classification: 3 })
    expect(restricted.find(ref)).to be_nil
    expect(store.find(ref)).not_to be_nil

    ref = round_trip(location)
    context.update_edge(outgoing(ref, :SUBJECT_Incident).first[:link].ref, attrs: { classification: 3 })
    expect(restricted.find(ref)).to be_nil
    expect(store.find(ref)).not_to be_nil
  end

  it "rejects duplicate objects, missing subjects and inconsistent scalar projections on read" do
    first = round_trip(location)
    context.insert_edge(:OBJECT_Location, from: first, to: context.insert_node(:City))
    expect(store.find(first)).to be_nil
    second = round_trip(count)
    context.delete_edge(outgoing(second, :SUBJECT_Incident).first[:link].ref)
    expect(store.find(second)).to be_nil
    third = round_trip(count)
    context.update_node(third, properties: { amount: 6 })
    expect(store.find(third)).to be_nil
  end
end
