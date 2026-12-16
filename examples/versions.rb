# frozen_string_literal: true

require "pglpg/statements"

module EditionsExample
  Vocabulary = Pglpg::Statements.define do
    property :extent, version: 1 do
      subject :Book
      datatype :string
      label en: "Extent"
      qualifier :edition, :string
    end

    property :extent, version: 2 do
      subject :Book
      datatype :quantity
      unit :page
      label en: "Pages", fr: "Pages"
      description en: "Pages in this edition"
      aliases en: ["Page count", "Length"]
      qualifier :edition, :date
    end
  end

  Book = Pglpg::Ref.new(:books, :node, 1)
  Original = Vocabulary.build(subject: Book, property: :extent, definition_version: 1,
                              value: "xi + 524 pp.", qualifiers: { edition: "First" })
  Current = Vocabulary.build(subject: Book, property: :extent, value: 524,
                             qualifiers: { edition: Date.new(2026, 1, 1) })
  Restored = Vocabulary.build(**Original.to_attributes)
end

if $PROGRAM_NAME == __FILE__
  puts "Original (v#{EditionsExample::Restored.definition_version}): #{EditionsExample::Restored.value}"
  puts "Current (v#{EditionsExample::Current.definition_version}): #{EditionsExample::Current.value.amount} pages"
end
