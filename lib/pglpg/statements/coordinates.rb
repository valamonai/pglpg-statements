# frozen_string_literal: true

module Pglpg
  module Statements
    Coordinates = Data.define(:latitude_literal, :longitude_literal, :precision_literal, :globe) do
      def initialize(latitude_literal:, longitude_literal:, precision_literal: nil, globe: :earth)
        unless globe.is_a?(Symbol) && !globe.empty?
          raise ValidationError.new(:invalid_value, [:globe], "expected a globe symbol")
        end

        super(latitude_literal: degrees(latitude_literal, :latitude),
              longitude_literal: degrees(longitude_literal, :longitude),
              precision_literal: precision_literal.nil? ? nil : degrees(precision_literal, :precision), globe:)
        unless (-90..90).cover?(latitude) && (-180..180).cover?(longitude)
          raise ValidationError.new(:invalid_coordinates, [:coordinates], "coordinates outside degree limits")
        end
        if precision && !precision.positive?
          raise ValidationError.new(:invalid_precision, [:precision], "expected a positive precision in degrees")
        end
      end

      def latitude = Decimal.number(latitude_literal)
      def longitude = Decimal.number(longitude_literal)
      def precision = Decimal.number(precision_literal)

      private

      def degrees(value, field)
        value = BigDecimal(value.to_s) if value.is_a?(Float) && value.finite?
        Decimal.literal(value, field)
      end
    end
  end
end
