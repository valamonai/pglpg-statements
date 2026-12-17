# frozen_string_literal: true

require "date"
require "pglpg"
require_relative "statements/version"
require_relative "statements/validation_error"
require_relative "statements/decimal"
require_relative "statements/quantity"
require_relative "statements/calendar_date"
require_relative "statements/coordinates"
require_relative "statements/values"
require_relative "statements/statement"
require_relative "statements/property_definition"
require_relative "statements/declaration"
require_relative "statements/normalized_value"
require_relative "statements/identity"
require_relative "statements/vocabulary"
require_relative "statements/session"
require_relative "statements/codec"
require_relative "statements/graph_schema"
require_relative "statements/canonical_storage"
require_relative "statements/graph_rows"
require_relative "statements/query"
require_relative "statements/graph_storage"

module Pglpg
  module Statements
    def self.define(&block)
      Vocabulary.new(&block)
    end
  end
end
