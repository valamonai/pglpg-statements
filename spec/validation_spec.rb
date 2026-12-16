# frozen_string_literal: true

require_relative "../examples/incident"

RSpec.describe "Structured validation" do
  def error_at(code, *path)
    raise_error(Pglpg::Statements::ValidationError) do |error|
      expect(error).to be_a(ArgumentError)
      expect(error.code).to eq(code)
      expect(error.path).to eq(path)
      expect(error.path).to be_frozen
    end
  end

  let(:vocabulary) { IncidentExample::Vocabulary }
  let(:incident) { IncidentExample::Incident }
  let(:count) { { subject: incident, property: :injured_count, value: 5 } }

  it "rejects duplicate properties and duplicate fields rather than taking the last declaration" do
    expect do
      Pglpg::Statements.define do
        2.times do
          property :size, version: 3 do
            subject :Book
            datatype :string
          end
        end
      end
    end.to error_at(:duplicate_property, :size, 3)

    expect do
      Pglpg::Statements.define do
        property :size do
          subject :Book
          subject :Person
          datatype :quantity
        end
      end
    end.to error_at(:duplicate_declaration, :size, 1, :subject)
  end

  it "identifies conflicting object and literal declarations" do
    expect do
      Pglpg::Statements.define do
        property :where do
          subject :Incident
          object :Location
          datatype :string
        end
      end
    end.to error_at(:invalid_definition, :where, 1, :value)
  end

  it "identifies conflicting qualifier and translation declarations" do
    expect do
      Pglpg::Statements.define do
        property :size do
          subject :Book
          datatype :quantity
          qualifier :edition, :string
          qualifier :edition, :date
        end
      end
    end.to error_at(:duplicate_declaration, :size, 1, :qualifiers, :edition)
    expect do
      Pglpg::Statements.define do
        property :where do
          subject :Incident
          object :Location
          label en: "Where"
          label en: "Place"
        end
      end
    end.to error_at(:duplicate_declaration, :where, 1, :labels, :en)
  end

  it "distinguishes the same qualifier name with different types on different properties" do
    registry = Pglpg::Statements.define do
      { size: :string, length: :date }.each do |id, type|
        property id do
          subject :Book
          datatype :quantity
          qualifier :edition, type
        end
      end
    end
    expect { registry.property_value(:edition, "First") }.to error_at(:ambiguous_qualifier, :qualifiers, :edition)
    pair = registry.definition_for(:size).qualifier_value(:edition, "First")
    expect(pair.value).to eq("First")
  end

  it "rejects invalid definition versions, unknown datatypes and malformed aliases" do
    expect do
      Pglpg::Statements.define { property(:name, version: 0) { subject :Book } }
    end.to error_at(:invalid_version, :name, :version)
    expect do
      Pglpg::Statements.define { property(:name) { datatype :unsupported } }
    end.to error_at(:invalid_definition, :name, 1, :datatype)
    expect do
      Pglpg::Statements.define { property(:name) { aliases en: "Title" } }
    end.to error_at(:invalid_definition, :name, 1, :aliases, :en)
  end

  it "points to the input that failed" do
    expect { vocabulary.build(**count, property: :unknown) }.to error_at(:unknown_property, :property)
    expect { vocabulary.build(**count, subject: 9) }.to error_at(:invalid_ref, :subject)
    expect { vocabulary.build(**count, property: :occurred_at, value: "sensitive") }
      .to error_at(:invalid_ref, :value)
    expect { vocabulary.build(**count, value: "5") }.to error_at(:invalid_value, :value)
    wrong_unit = Pglpg::Statements::Values.quantity(5, unit: :book)
    expect { vocabulary.build(**count, value: wrong_unit) }.to error_at(:unit_mismatch, :value)
    expect { vocabulary.build(**count, qualifiers: { unknown: 5 }) }
      .to error_at(:unknown_qualifier, :qualifiers, :unknown)
  end

  it "points to the exact occurrence of a repeated qualifier" do
    good = vocabulary.property_value(:as_of, Time.utc(2026, 12, 15))
    bad = Pglpg::Statements::PropertyValue.new(:as_of, "not a time")
    expect { vocabulary.build(**count, qualifiers: [good, bad]) }
      .to error_at(:invalid_value, :qualifiers, 1, :as_of)
    other = Pglpg::Ref.new(:other, :node, 1)
    expect { vocabulary.build(**count, qualifiers: { population: other }) }
      .to error_at(:graph_mismatch, :qualifiers, :population)
  end
end
