# frozen_string_literal: true

require_relative "support/graph_fixture"

RSpec.describe Pglpg::Statements::GraphStorage, "#find_or_create" do
  include_context "statement graph"

  let(:middle) { graph.for(viewer: GraphFixture::Viewer.new(2, nil)) }
  let(:other) { vocabulary.for(middle, storage: :graph) }
  let(:qualified) do
    pair = vocabulary.property_value(:population, population)
    store.build(**count.to_attributes, qualifiers: [pair, pair])
  end

  it "reconstructs mixed canonical paths under the same visibility and identity rules as find" do
    refs = [count, qualified, location].map { |item| store.find_or_create(item) }
    storage = described_class.new
    [context, middle].each do |viewer|
      expected = refs.filter_map do |ref|
        record = storage.find(viewer, ref, vocabulary:)
        [ref, record] if record
      end.to_h
      expect(storage.find_canonical_many(viewer, refs + [refs.first, store.reify(count), incident], vocabulary:)).to eq(expected)
      expect(storage.find_canonical_many(viewer, [], vocabulary:)).to eq({})
    end
  end

  it "persists a scalar batch in order and rolls back all siblings on collision" do
    skip "requires batch inserts" unless context.respond_to?(:insert_nodes)

    storage = described_class.new
    second = store.build(subject: incident, property: :injured_count, value: 8)
    refs = storage.insert_scalar_batch(context, [count, second], vocabulary:)
    expect(refs.map { |ref| store.find(ref).statement }).to eq([count, second])
    third = store.build(subject: incident, property: :injured_count, value: 9)
    expect { storage.insert_scalar_batch(context, [third, count], vocabulary:) }.to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(2)
  end

  it "retains canonical identity when reading a mapped day before the Gregorian reform" do
    day = values.date("1500-03-01", calendar: :julian, precision: :day, gregorian: Date.new(1500, 3, 1))
    original = store.build(subject: document, property: :recorded, definition_version: 1, value: day)
    ref = store.find_or_create(original)
    restored = store.find(ref).statement
    expect(restored).to eql(original)
    expect(vocabulary.identity_key(restored)).to eq(vocabulary.identity_key(original))
    expect(store.find_or_create(restored)).to eq(ref)
  end

  it "keeps fresh reifications separate from a canonical location or count" do
    [location, count].each do |candidate|
      first = store.reify(candidate)
      ref = store.find_or_create(candidate)
      expect(context.find(ref)).to be_label(:CanonicalStatement)
      expect(store.find(ref).statement).to eql(candidate)
      expect(store.find_or_create(candidate)).to eq(ref)
      expect([first, ref, store.reify(candidate)].uniq.size).to eq(3)
    end
    expect(context.match.node(:s, :Statement).count).to eq(6)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(2)
  end

  # Stop both connections after lookup and before either INSERT. A start
  # barrier alone could accidentally test two sequential calls.
  def race(first, second = first)
    ready = Queue.new
    release = Queue.new
    allow(GraphFixture::Policy).to receive(:authorize?).and_wrap_original do |policy, request|
      if request.operation == :insert_node && !release.closed?
        ready << GraphFixture::Database.lease_connection.object_id
        release.pop(timeout: 10)
      end
      policy.call(request)
    end
    session = store
    workers = [first, second].map do |candidate|
      Thread.new do
        GraphFixture::Database.connection_pool.with_connection do
          GraphFixture::Database.cache do
            GraphFixture::Database.transaction { session.find_or_create(candidate) }
          end
        end
      end
    end
    connections = 2.times.map { ready.pop(timeout: 5) }
    release.close
    refs = workers.map(&:value)
    expect(connections.compact.uniq.size).to eq(2)
    expect(refs.uniq.size).to eq(1)
    refs.first
  ensure
    release.close
    workers&.each(&:join)
  end

  it "reuses one identity when concurrent quantities use different units", :concurrent do
    meters = store.build(subject: incident, property: :distance, value: 1200)
    kilometers = store.build(**meters.to_attributes, value: values.quantity("1.20", unit: :km))
    ref = race(meters, kilometers)
    expect(vocabulary.equivalent?(store.find(ref).statement, meters)).to be(true)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(1)
  end

  it "refuses reversed stored endpoints even when the symmetric identity would match" do
    other_incident = context.insert_node(:Incident)
    pair = store.build(subject: incident, property: :related, value: other_incident)
    ref = store.find_or_create(pair)
    { SUBJECT_Incident: pair.value, OBJECT_Incident: pair.subject }.each do |type, target|
      context.delete_edge(outgoing(ref, type).first[:link].ref)
      context.insert_edge(type, from: ref, to: target)
    end
    expect(store.find(ref)).to be_nil
    expect { store.find_or_create(pair) }.to raise_error(Pglpg::WriteRejected)
  end

  it "commits one false statement across concurrent retries", :concurrent do
    candidate = store.build(subject: incident, property: :verified, value: false, qualifiers: { reviewed: false })
    ref = race(candidate)
    expect(store.find(ref).statement).to eql(candidate)
    expect(context.match.node(:s, :CanonicalScalarStatement).count).to eq(1)
  end

  it "stores a symmetric pair in canonical order and reuses it in reverse" do
    left = incident
    right = context.insert_node(:Incident)
    first = store.build(subject: right, property: :related, value: left)
    second = store.build(subject: left, property: :related, value: right)
    expect(first).to eql(second)
    expect(first.subject).to eq(left)
    ref = store.find_or_create(first)
    expect(store.find_or_create(second)).to eq(ref)
    expect(store.find(ref).statement).to eql(first)
    expect(store.query(:related).where(subject: left, value: right).map(&:ref)).to eq([ref])
  end

  it "commits one location and one pair of endpoints across competing transactions", :concurrent do
    ref = race(location)
    expect(store.find_or_create(location)).to eq(ref)
    expect(store.find(ref).statement).to eq(location)
    expect(context.match.node(:s, :Statement).count).to eq(1)
    expect(outgoing(ref, :SUBJECT_Incident).map { |r| r[:target].ref }).to eq([incident])
    expect(outgoing(ref, :OBJECT_Location).map { |r| r[:target].ref }).to eq([city])
  end

  it "commits a single count and preserves exactly the repeated qualifiers on retry", :concurrent do
    ref = race(qualified)
    expect(store.find_or_create(qualified)).to eq(ref)
    expect(store.find(ref).statement).to eq(qualified)
    expect(context.match.node(:s, :ScalarStatement).count).to eq(1)
    expect(outgoing(ref, :SUBJECT_Incident).size).to eq(1)
    expect(outgoing(ref, :QUALIFIER).map { |r| r[:link][:position] }).to contain_exactly(0, 1)
  end

  it "preserves the first spelling and ordering on semantically equal retries" do
    pairs = [vocabulary.property_value(:note, "B"), vocabulary.property_value(:note, "A")]
    original = store.build(**count.to_attributes, value: values.quantity("+5.00"), qualifiers: pairs)
    ref = store.find_or_create(original)
    retry_value = store.build(**count.to_attributes, qualifiers: pairs.reverse)
    expect(store.find_or_create(retry_value)).to eq(ref)
    expect(store.find(ref).statement).to eql(original)
    expect(store.find_or_create(count)).not_to eq(ref)
    expect(store.find_or_create(store.build(**count.to_attributes, value: 3))).not_to eq(ref)
    expect(context.find(ref)[:identity_digest]).to eq(vocabulary.identity_key(original).digest)
  end

  it "isolates identity domains and normalizes domain symbols without adopting a mutable input" do
    name = +"alpha"
    alpha = vocabulary.for(context, storage: described_class.new(domain: name))
    name.replace("beta")
    beta = vocabulary.for(context, storage: described_class.new(domain: name))
    ref = alpha.find_or_create(count)
    expect(vocabulary.for(context, storage: described_class.new(domain: :alpha)).find_or_create(count)).to eq(ref)
    expect([ref, beta.find_or_create(count), store.find_or_create(count)].uniq.size).to eq(3)
    expect(beta.find(ref)).to be_nil
    expect(alpha.find(ref).statement).to eq(count)
    expect { described_class.new(domain: "") }.to raise_error(Pglpg::Statements::ValidationError)
  end

  it "uses the declared definition version and distinguishes references to individual occurrences" do
    refs = [1, 2].map do |version|
      statement = store.build(subject: document, property: :recorded, definition_version: version, value: values.unknown)
      store.find_or_create(statement)
    end
    expect(refs.uniq.size).to eq(2)
    expect(refs.map { |ref| store.find(ref).statement.definition_version }).to eq([1, 2])
    citations = [store.find_or_create(count), store.reify(count)].map do |target|
      store.find_or_create(store.build(subject: document, property: :cites, value: target))
    end
    expect(citations.uniq.size).to eq(2)
  end

  it "refuses forced collisions without altering the subject, object or scalar payload" do
    allow(Digest::SHA256).to receive(:hexdigest).and_return("collision")
    ref = store.find_or_create(location)
    [store.build(**location.to_attributes, value: context.insert_node(:City)),
     store.build(**location.to_attributes, subject: context.insert_node(:Incident)), count].each do |candidate|
      expect { store.find_or_create(candidate) }.to raise_error(Pglpg::WriteRejected, "write rejected")
    end
    expect(store.find_or_create(location)).to eq(ref)
    expect(store.find(ref).statement).to eq(location)
    expect(context.match.node(:s, :Statement).count).to eq(1)
    scalar = vocabulary.for(context, storage: described_class.new(domain: :other))
    number = scalar.find_or_create(count)
    [store.build(**count.to_attributes, value: 3), qualified].each do |candidate|
      expect { scalar.find_or_create(candidate) }.to raise_error(Pglpg::WriteRejected)
    end
    expect(scalar.find(number).statement).to eq(count)
  end

  it "refuses to repair missing links or silently bind a different endpoint to the old key" do
    ref = store.find_or_create(location)
    context.delete_edge(outgoing(ref, :OBJECT_Location).first[:link].ref)
    expect { store.find_or_create(location) }.to raise_error(Pglpg::WriteRejected)
    expect(outgoing(ref, :OBJECT_Location)).to be_empty
    replacement = context.insert_node(:City)
    context.insert_edge(:OBJECT_Location, from: ref, to: replacement)
    expect(store.find(ref)).to be_nil
    expect { store.find_or_create(location) }.to raise_error(Pglpg::WriteRejected)
    expect(outgoing(ref, :OBJECT_Location).map { |r| r[:target].ref }).to eq([replacement])
    expect(context.match.node(:s, :Statement).count).to eq(1)
  end

  it "requires trusted access even on hits and leaves independent reification available" do
    expect { restricted.find_or_create(count) }.to raise_error(Pglpg::NotTrusted)
    ref = store.find_or_create(count)
    expect(restricted.find(ref).statement).to eq(count)
    expect { restricted.find_or_create(count) }.to raise_error(Pglpg::NotTrusted)
    expect(restricted.reify(count)).not_to eq(ref)
  end

  it "enforces node and link authorization on hits without updating the existing records" do
    ref = store.find_or_create(qualified)
    rejecting = graph.for(viewer: GraphFixture::Viewer.new(3, 1))
    session = vocabulary.for(rejecting, storage: :graph)
    expect { session.find_or_create(qualified) }.to raise_error(Pglpg::WriteRejected)
    storage = described_class.new(node_attrs: { classification: 3 })
    expect { vocabulary.for(middle, storage:).find_or_create(qualified) }.to raise_error(Pglpg::WriteRejected)
    expect(context.find(ref).attrs[:classification]).to eq(1)
    expect(store.find(ref).statement).to eq(qualified)
  end

  it "checks the same public write requests on a retry as on first insertion" do
    candidate = qualified
    calls = []
    allow(GraphFixture::Policy).to receive(:authorize?).and_wrap_original do |policy, request|
      calls << request
      policy.call(request)
    end
    ref = store.find_or_create(candidate)
    original = calls.dup
    expect(original.map(&:operation)).to eq(%i[insert_node insert_edge insert_edge insert_edge])
    calls.clear
    expect(store.find_or_create(candidate)).to eq(ref)
    expect(calls).to eq(original)
  end

  it "refuses canonical hits if the subject, object or qualifier target is now hidden" do
    [location, qualified].zip([city, population]).each do |candidate, target|
      ref = store.find_or_create(candidate)
      context.update_node(target, attrs: { classification: 3 })
      expect(other.find(ref)).to be_nil
      expect { other.find_or_create(candidate) }.to raise_error(Pglpg::WriteRejected, "write rejected")
    end
    ref = store.find_or_create(count)
    context.update_node(incident, attrs: { classification: 3 })
    expect(other.find(ref)).to be_nil
    expect { other.find_or_create(count) }.to raise_error(Pglpg::WriteRejected, "write rejected")
    expect(store.find_or_create(count)).to eq(ref)
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(3)
  end

  it "returns the same refusal for hidden or absent targets, hidden links and a hidden key owner" do
    secret = context.insert_node(:City, attrs: { classification: 3 })
    hidden = store.build(**location.to_attributes, value: secret)
    missing = store.build(**location.to_attributes, value: graph.ref(:node, 999_999))
    storage = described_class.new(node_attrs: { classification: 3 })
    concealed = vocabulary.for(context, storage:).find_or_create(location)
    expect(other.find(concealed)).to be_nil
    ref = store.find_or_create(qualified)
    context.update_edge(outgoing(ref, :QUALIFIER).first[:link].ref, attrs: { classification: 3 })
    [hidden, missing, location, qualified].each do |candidate|
      expect { other.find_or_create(candidate) }.to raise_error(Pglpg::WriteRejected, "write rejected") do |error|
        expect(error.cause).to be_nil
      end
    end
    expect(context.match.node(:s, :CanonicalStatement).count).to eq(2)
    expect(store.find_or_create(qualified)).to eq(ref)
  end

  it "rolls back the key and earlier links after a late denial, allowing a successful retry" do
    rejecting = graph.for(viewer: GraphFixture::Viewer.new(3, 1))
    session = vocabulary.for(rejecting, storage: :graph)
    expect { session.find_or_create(qualified) }.to raise_error(Pglpg::WriteRejected)
    expect(context.match.node(:s, :Statement).count).to eq(0)
    expect(context.match.node(:s).out(:SUBJECT_Incident, :i).count).to eq(0)
    expect(context.match.node(:s).out(:QUALIFIER, :q).count).to eq(0)
    expect(store.find(store.find_or_create(qualified)).statement).to eql(qualified)
  end

  it "keeps canonical creation inside the caller transaction" do
    candidate = qualified
    GraphFixture::Database.transaction(requires_new: true) do
      store.find_or_create(candidate)
      raise ActiveRecord::Rollback
    end
    expect(context.match.node(:s, :Statement).count).to eq(0)
    expect(store.find(store.find_or_create(candidate)).statement).to eql(candidate)
  end
end
