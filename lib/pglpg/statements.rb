# frozen_string_literal: true

require "date"
require "pglpg"
require_relative "statements/version"
require_relative "statements/validation_error"
require_relative "statements/statement"
require_relative "statements/property_definition"
require_relative "statements/declaration"
require_relative "statements/vocabulary"
require_relative "statements/session"

module Pglpg
  module Statements
    def self.define(&block)
      Vocabulary.new(&block)
    end
  end
end
