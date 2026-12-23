# frozen_string_literal: true

require "json"

module Pglpg
  module Statements
    # A versioned interchange format, independent of any database schema.
    # Decode only the listed tags, then check the full shape for silent loss.
    module Codec
      VERSION = 1

      class << self
        def dump(value)
          JSON.generate("version" => VERSION, "value" => encode(value))
        rescue JSON::GeneratorError
          invalid!
        end

        def load(json, vocabulary: nil)
          invalid! unless json.is_a?(String)
          envelope = JSON.parse(json, allow_duplicate_key: false)
          invalid! unless envelope.is_a?(Hash) && envelope.keys.sort == %w[value version]
          unless envelope["version"].eql?(VERSION)
            raise ValidationError.new(:unsupported_version, [:version], "unsupported codec version")
          end

          data = envelope["value"]
          value = if data.nil?
                    nil
                  elsif data.is_a?(Hash) && data["type"] == "statement"
                    decode_statement(data, vocabulary)
                  else
                    decode_value(data)
                  end
          invalid! unless data.eql?(encode(value))
          value
        rescue ValidationError
          raise
        rescue JSON::ParserError, KeyError, ArgumentError, TypeError, RangeError, ZeroDivisionError
          invalid!
        end

        private

        def encode(value)
          return nil if value.nil?
          return encode_value(value) unless value.is_a?(Statement)

          { "type" => "statement", "subject" => encode_value(value.subject),
            "property" => value.property.to_s, "definition_version" => value.definition_version,
            "value" => encode_value(value.value),
            "qualifiers" => value.qualifiers.map { |pair| [pair.property.to_s, encode_value(pair.value)] } }
        end

        def encode_value(value)
          case value
          when Values.unknown, Values.no_value
            { "type" => value.kind.to_s }
          when Ref
            Values.node!(value, [:value])
            { "type" => "node", "graph" => value.graph.to_s, "id" => value.id.to_s }
          when true, false
            { "type" => "boolean", "value" => value }
          when String
            { "type" => "string", "text" => value }
          when Quantity
            { "type" => "quantity", "amount" => value.amount_literal, "min" => value.min_literal,
              "max" => value.max_literal, "unit" => value.unit&.to_s, "approximate" => value.approximate? }
          when Coordinates
            { "type" => "coordinates", "latitude" => value.latitude_literal, "longitude" => value.longitude_literal,
              "precision" => value.precision_literal, "globe" => value.globe.to_s }
          when CalendarDate
            # The decoder reads proleptic Gregorian dates. Convert the same absolute day before formatting.
            { "type" => "calendar_date", "literal" => value.literal, "calendar" => value.calendar.to_s,
              "precision" => value.precision&.to_s, "gregorian" => value.gregorian&.gregorian&.iso8601 }
          when Time
            unless value.utc_offset.is_a?(Integer)
              raise ValidationError.new(:unsupported_conversion, [:offset], "expected a whole-second time offset")
            end
            { "type" => "time", "seconds" => value.to_i.to_s, "fraction" => value.subsec.to_r.to_s,
              "offset" => value.utc_offset, "utc" => value.utc? }
          when Date
            unless value.instance_of?(Date)
              raise ValidationError.new(:unsupported_conversion, [:value], "use Time for timestamps")
            end
            { "type" => "date", "literal" => value.iso8601, "start" => value.start.to_s }
          else
            raise ValidationError.new(:invalid_value, [:value], "unsupported codec value")
          end
        end

        def decode_statement(data, vocabulary)
          unless vocabulary.is_a?(Vocabulary)
            raise ValidationError.new(:missing_vocabulary, [:vocabulary], "a statement requires its vocabulary")
          end
          pairs = data.fetch("qualifiers")
          invalid! unless pairs.is_a?(Array)
          qualifiers = pairs.map do |pair|
            invalid! unless pair.is_a?(Array) && pair.size == 2
            PropertyValue.new(identifier(pair[0]), decode_value(pair[1]))
          end
          vocabulary.build(subject: decode_value(data.fetch("subject")), property: identifier(data.fetch("property")),
                           value: decode_value(data.fetch("value")), qualifiers:,
                           definition_version: data.fetch("definition_version"))
        end

        def decode_value(data)
          invalid! unless data.is_a?(Hash)
          case data.fetch("type")
          when "unknown" then Values.unknown
          when "no_value" then Values.no_value
          when "node" then Ref.new(identifier(data.fetch("graph")), :node, Integer(data.fetch("id"), 10))
          when "boolean"
            flag = data.fetch("value")
            invalid! unless flag.equal?(true) || flag.equal?(false)
            flag
          when "string" then text(data.fetch("text")).freeze
          when "quantity"
            Values.quantity(data.fetch("amount"), min: data.fetch("min"), max: data.fetch("max"),
                            unit: optional_id(data.fetch("unit")), approximate: data.fetch("approximate"))
          when "coordinates"
            Values.coordinates(data.fetch("latitude"), data.fetch("longitude"),
                               precision: data.fetch("precision"), globe: identifier(data.fetch("globe")))
          when "calendar_date"
            day = data.fetch("gregorian")
            Values.date(data.fetch("literal"), calendar: identifier(data.fetch("calendar")),
                        precision: optional_id(data.fetch("precision")),
                        gregorian: day.nil? ? nil : Date.iso8601(text(day), Date::GREGORIAN))
          when "date"
            start = data.fetch("start")
            reform = { "-Infinity" => Date::GREGORIAN, "Infinity" => Date::JULIAN }.fetch(start) { Float(start) }
            Date.iso8601(text(data.fetch("literal")), reform).freeze
          when "time"
            seconds = Integer(data.fetch("seconds"), 10)
            fraction = text(data.fetch("fraction"))
            invalid! unless /\A\d+\/[1-9]\d*\z/.match?(fraction) && data.fetch("offset").is_a?(Integer)
            instant = Time.at(seconds + Rational(fraction))
            (data.fetch("utc") ? instant.utc : instant.getlocal(data["offset"])).freeze
          else
            invalid!
          end
        end

        def text(value)
          invalid! unless value.is_a?(String)
          value
        end

        def identifier(value) = text(value).to_sym
        def optional_id(value) = value.nil? ? nil : identifier(value)

        def invalid!
          raise ValidationError.new(:invalid_encoding, [:payload], "invalid statement codec payload")
        end
      end
    end
  end
end
