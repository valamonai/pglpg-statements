# frozen_string_literal: true

module Pglpg
  module Statements
    class ValidationError < ArgumentError
      attr_reader :code, :path

      def initialize(code, path, message)
        @code = code
        @path = path.freeze
        super(message)
      end
    end
  end
end
