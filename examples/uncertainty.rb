# frozen_string_literal: true

require_relative "incident"

module UncertaintyExample
  V = Pglpg::Statements::Values
  Codec = Pglpg::Statements::Codec
  Vocabulary = IncidentExample::Vocabulary

  AtLeastFive = Vocabulary.build(subject: IncidentExample::Incident, property: :injured_count,
                                 value: V.quantity(min: 5))
  Restored = Codec.load(Codec.dump(AtLeastFive), vocabulary: Vocabulary)

  # This pair comes from the host application. No conversion is inferred.
  ReportedDay = V.date("۱۴۰۵-۰۱-۰۱", calendar: :jalali, precision: :day, gregorian: Date.new(2026, 3, 21))
  Distance = V.quantity("1.2300", unit: :km, approximate: true)
  RestoredDay = Codec.load(Codec.dump(ReportedDay))
end

if $PROGRAM_NAME == __FILE__
  puts "At least #{UncertaintyExample::Restored.value.min} people injured"
  day = UncertaintyExample::RestoredDay
  puts "Reported day: #{day.literal} (#{day.calendar}), mapped by the host to #{day.to_date.iso8601}"
  puts "Estimated distance: #{UncertaintyExample::Distance.amount_literal} km"
end
