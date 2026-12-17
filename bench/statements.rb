# frozen_string_literal: true

require "json"
require_relative "../examples/postgresql"

# One client, committed fixtures, public graph operations, no timing threshold.
# Check both answers and graph call budgets, independent of runner speed.
class StatementBenchmark
  include PostgreSQLExample

  def initialize
    @url = ENV.fetch("PGLPG_STATEMENTS_BENCH_DATABASE_URL")
    raise "use a separate benchmark database" if @url.empty? || @url == ENV["PGLPG_STATEMENTS_DATABASE_URL"]

    @samples = Integer(ENV.fetch("SAMPLES", "30"))
    raise "expected positive SAMPLES" unless @samples.positive?
  end

  def run
    Database.establish_connection(@url)
    Graph.storage.create!
    created = true
    Database.transaction { seed }
    results = measurements
    puts JSON.pretty_generate(environment: environment, samples: @samples, results:)
  ensure
    Graph.storage.drop! if created
    Database.remove_connection if Database.connected?
  end

  private

  def environment
    { ruby: RUBY_DESCRIPTION, statements: Pglpg::Statements::VERSION, pglpg: Pglpg::VERSION,
      active_record: ActiveRecord.version.to_s, pg: PG::VERSION,
      postgres: Database.lease_connection.select_value("SHOW server_version") }
  end

  def session(tenant, importer:)
    context = Graph.for(viewer: Viewer.new(tenant, importer))
    attrs = { tenant_id: tenant }
    storage = Pglpg::Statements::GraphStorage.new(domain: tenant.to_s, node_attrs: attrs, edge_attrs: attrs)
    Vocabulary.for(context, storage:)
  end

  def seed
    @reader = session(7, importer: false)
    @writer = session(7, importer: true)
    ctx = Graph.for(viewer: Viewer.new(7, true))
    attrs = { tenant_id: 7 }
    @incident = ctx.insert_node(:Incident, attrs:)
    @city = ctx.insert_node(:Location, attrs:)
    @population = ctx.insert_node(:Concept, attrs:)
    @location = @writer.build(subject: @incident, property: :occurred_at, value: @city)
    @canonical = @writer.find_or_create(@location)
    pair = Vocabulary.property_value(:population, @population)
    @repeated = @writer.reify(@writer.build(subject: @incident, property: :injured_count, value: 1,
                                             qualifiers: [pair] * 64))
    @visible = 256.times.map do |index|
      value = 1 + index % 8
      ref = @writer.reify(@writer.build(subject: @incident, property: :injured_count,
                                        value:, qualifiers: { population: @population }))
      [value, ref]
    end
    hidden = session(8, importer: true)
    other = Graph.for(viewer: Viewer.new(8, true)).insert_node(:Incident, attrs: { tenant_id: 8 })
    32.times { hidden.reify(hidden.build(subject: other, property: :injured_count, value: 99)) }
  end

  def measurements
    above = @reader.query(:injured_count).where(amount: Pglpg.gt(3))
    matching = @visible.select { |amount, _| amount > 3 }
    expected = matching.sort_by { |amount, ref| [-amount, ref.id] }.first(25).map(&:last)
    locations = @reader.query(:occurred_at).where(subject: @incident)
    page = above.order(amount: :desc).limit(25)
    {
      location: measure(@city, 3) { locations.first.statement.value },
      canonical_retry: measure(@canonical, 3) { @writer.find_or_create(@location) },
      repeated_qualifiers: measure([@population] * 64, 3) { @reader.find(@repeated).statement.qualifiers.map(&:value) },
      first_page: measure(expected, 2) { page.map(&:ref) },
      visible_count: measure(matching.size, 4) { above.count }
    }
  end

  def measure(expected, budget, &operation)
    3.times { raise "incorrect warmup" unless operation.call == expected }
    calls = []
    durations = []
    subscribe = lambda do |*event|
      payload = event.last
      next if payload[:cached] || payload[:name] == "SCHEMA"

      calls.last[:sql] += 1
      calls.last[:graph] += 1 if payload[:name] == "Pglpg"
    end
    ActiveSupport::Notifications.subscribed(subscribe, "sql.active_record") do
      @samples.times do
        calls << { graph: 0, sql: 0 }
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        actual = operation.call
        durations << (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000
        raise "unexpected result" unless actual == expected
        raise "graph calls outside 1..#{budget}" unless calls.last[:graph].between?(1, budget)
      end
    end
    durations.sort!
    { median_ms: durations[(@samples - 1) / 2].round(3), p95_ms: durations[(@samples * 0.95).ceil - 1].round(3),
      max_graph_calls: calls.map { |n| n[:graph] }.max, max_sql_events: calls.map { |n| n[:sql] }.max }
  end
end

StatementBenchmark.new.run if $PROGRAM_NAME == __FILE__
