# strict: true

module SpinZone
  # One UTC-offset / DST / abbreviation rule active at an instant.
  class Period
    attr_reader :offset, :abbreviation

    def initialize(offset, dst, abbreviation)
      @offset = offset
      @dst = dst
      @abbreviation = abbreviation
    end

    def dst? = @dst
    def utc_offset = @offset

    def format_offset
      sign = @offset.negative? ? "-" : "+"
      total = @offset.abs
      hours = total / 3_600
      mins = (total % 3_600) / 60
      secs = total % 60
      base = "#{sign}#{two_digits(hours)}:#{two_digits(mins)}"
      secs.zero? ? base : "#{base}:#{two_digits(secs)}"
    end

    def ==(other)
      case other
      when Period
        @offset == other.offset && @dst == other.dst? && @abbreviation == other.abbreviation
      else
        false
      end
    end

    def to_s
      suffix = @dst ? " (DST)" : ""
      "#{format_offset} #{@abbreviation}#{suffix}"
    end

    private

    def two_digits(value) = value < 10 ? "0#{value}" : value.to_s
  end
end
