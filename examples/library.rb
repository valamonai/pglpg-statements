# frozen_string_literal: true

require "pglpg/statements"

module LibraryExample
  Vocabulary = Pglpg::Statements.define do
    property :written_by do
      subject :Book
      object :Person
      qualifier :role, :string
    end

    property :page_count do
      subject :Book
      datatype :quantity
      unit :page
    end
  end

  Graph = Pglpg::Graph.define(:library) do
    node :Book
    node :Person
  end
  Book = Graph.ref(:node, 1)
  Author = Graph.ref(:node, 2)
  Credit = Vocabulary.build(subject: Book, property: :written_by, value: Author,
                            qualifiers: { role: "Co-author" })
  Length = Vocabulary.build(subject: Book, property: :page_count, value: 320)
end

if $PROGRAM_NAME == __FILE__
  puts "Credit: #{LibraryExample::Credit.qualifiers.first.value}"
  puts "Page count: #{LibraryExample::Length.value.amount}"
end
