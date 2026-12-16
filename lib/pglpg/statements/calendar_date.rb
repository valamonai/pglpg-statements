# frozen_string_literal: true

module Pglpg
  module Statements
    # The host validates calendar-specific source literals and can supply a
    # Gregorian equivalent for a known day. No calendar conversion is inferred.
    CalendarDate = Data.define(:literal, :calendar, :precision, :gregorian) do
      def initialize(literal:, calendar: :gregorian, precision: nil, gregorian: nil)
        unless literal.is_a?(String) && !literal.strip.empty?
          raise ValidationError.new(:invalid_date, [:literal], "expected a date literal")
        end
        unless calendar.is_a?(Symbol) && !calendar.empty?
          raise ValidationError.new(:invalid_calendar, [:calendar], "expected a calendar symbol")
        end
        unless [nil, :year, :month, :day].include?(precision)
          raise ValidationError.new(:invalid_precision, [:precision], "unsupported date precision")
        end
        unless gregorian.nil? || (gregorian.instance_of?(Date) && calendar != :gregorian && precision == :day)
          raise ValidationError.new(:unsupported_conversion, [:gregorian], "only a host-supplied day can map to a date")
        end
        super(literal: -literal, calendar:, precision:, gregorian: gregorian&.dup&.freeze)
        validate_gregorian! if calendar == :gregorian
      end

      def to_date
        return gregorian if gregorian
        return Date.iso8601(literal, Date::GREGORIAN) if calendar == :gregorian && precision == :day

        raise ValidationError.new(:unsupported_conversion, [:date], "no exact Gregorian day available")
      end

      private

      def validate_gregorian!
        parts = /\A(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?\z/.match(literal)
        unless parts && Date.valid_date?(parts[1].to_i, (parts[2] || 1).to_i, (parts[3] || 1).to_i, Date::GREGORIAN)
          raise ValidationError.new(:invalid_date, [:literal], "invalid Gregorian date")
        end
        if (precision == :day && !parts[3]) || (precision == :month && !parts[2])
          raise ValidationError.new(:invalid_precision, [:precision], "precision exceeds the source date")
        end
      end
    end
  end
end
