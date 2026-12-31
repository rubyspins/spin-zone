# strict: true

module SpinZone
  # One annual transition rule from a POSIX TZ string (Mm.w.d, Jn or n, each with an optional time).
  class AnnualRule
    KIND_M = 1
    KIND_J = 2
    KIND_N = 3
    DEFAULT_TIME_SEC = 7_200

    attr_reader :kind, :month, :week, :wday, :day_of_year, :time_sec

    def initialize(kind, month, week, wday, day_of_year, time_sec)
      @kind = kind
      @month = month
      @week = week
      @wday = wday
      @day_of_year = day_of_year
      @time_sec = time_sec
    end

    # Exact UTC timestamp (epoch seconds) when this rule fires in calendar year, given the
    # offset active immediately before the transition.
    def transition_utc(year, from_offset) = (transition_day(year) * Calendar::SECONDS_PER_DAY) + @time_sec - from_offset

    private

    def transition_day(year)
      return month_week_day(year) if @kind == KIND_M

      jan1 = Calendar.days_from_civil(year, 1, 1)
      return jan1 + @day_of_year if @kind == KIND_N

      offset = @day_of_year - 1
      offset += 1 if Calendar.leap_year?(year) && @day_of_year >= 60
      jan1 + offset
    end

    def month_week_day(year)
      first = Calendar.days_from_civil(year, @month, 1)
      first_wday = Calendar.weekday_from_days(first)
      day = 1 + ((@wday - first_wday) % 7) + ((@week - 1) * 7)
      max_day = Calendar.days_in_month(year, @month)
      day -= 7 if day > max_day
      Calendar.days_from_civil(year, @month, day)
    end
  end

  # Cursor over a POSIX TZ string for recursive-descent parsing without regexes.
  class PosixScanner
    attr_reader :pos

    def initialize(text)
      @text = text
      @pos = 0
      @len = text.bytesize
    end

    def eof? = @pos >= @len
    def peek = @pos < @len ? @text.getbyte(@pos) : -1

    def consume(byte)
      return false unless peek == byte

      @pos += 1
      true
    end

    def read_name
      return read_quoted_name if peek == 60 # <

      start = @pos
      while @pos < @len
        byte = @text.getbyte(@pos)
        break unless letter?(byte)

        @pos += 1
      end
      raise InvalidTzfile, "invalid POSIX TZ abbreviation" if @pos - start < 3

      @text.byteslice(start, @pos - start)
    end

    def read_signed_offset(invert:)
      sign = 1
      if consume(45) # -
        sign = -1
      elsif consume(43) # +
        sign = 1
      end
      hours = read_uint(3)
      mins = consume(58) ? read_uint(2) : 0 # :
      secs = consume(58) ? read_uint(2) : 0 # :
      total = (hours * 3_600) + (mins * 60) + secs
      invert ? -sign * total : sign * total
    end

    def read_uint(max_digits)
      start = @pos
      val = 0
      count = 0
      while @pos < @len && count < max_digits
        byte = @text.getbyte(@pos)
        break if byte < 48 || byte > 57

        val = (val * 10) + (byte - 48)
        @pos += 1
        count += 1
      end
      raise InvalidTzfile, "expected integer in POSIX TZ string" if @pos == start

      val
    end

    def read_rule
      if consume(77) # M
        read_month_rule
      elsif consume(74) # J
        day = read_uint(3)
        raise InvalidTzfile, "invalid J rule day #{day}" if day < 1 || day > 365

        AnnualRule.new(AnnualRule::KIND_J, 0, 0, 0, day, read_optional_time)
      else
        day = read_uint(3)
        raise InvalidTzfile, "invalid n rule day #{day}" if day > 365

        AnnualRule.new(AnnualRule::KIND_N, 0, 0, 0, day, read_optional_time)
      end
    end

    private

    def read_quoted_name
      @pos += 1
      start = @pos
      @pos += 1 while @pos < @len && @text.getbyte(@pos) != 62 # >
      raise InvalidTzfile, "unterminated POSIX TZ abbreviation" unless @pos < @len && @pos > start

      name = @text.byteslice(start, @pos - start)
      @pos += 1
      name
    end

    def read_month_rule
      month = read_uint(2)
      raise InvalidTzfile, "expected dot in M rule" unless consume(46) # .

      week = read_uint(1)
      raise InvalidTzfile, "expected dot in M rule" unless consume(46) # .

      wday = read_uint(1)
      validate_month_rule(month, week, wday)
      AnnualRule.new(AnnualRule::KIND_M, month, week, wday, 0, read_optional_time)
    end

    def validate_month_rule(month, week, wday)
      raise InvalidTzfile, "invalid M rule month #{month}" if month < 1 || month > 12
      raise InvalidTzfile, "invalid M rule week #{week}" if week < 1 || week > 5
      raise InvalidTzfile, "invalid M rule weekday #{wday}" if wday > 6

      nil
    end

    def read_optional_time
      return AnnualRule::DEFAULT_TIME_SEC unless consume(47) # /

      read_signed_offset(invert: false)
    end

    def letter?(byte) = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
  end

  # RFC 8536 §3.3.1 POSIX TZ footer rule (fixed offset or annual DST transitions).
  class PosixRule
    attr_reader :std_period, :dst_period

    def self.parse(raw)
      return nil if raw.nil? || raw.empty?

      scanner = PosixScanner.new(raw)
      std_abbr = scanner.read_name
      std_offset = scanner.read_signed_offset(invert: true)
      std_period = Period.new(std_offset, false, std_abbr)
      return new(std_period, nil, nil, nil) if scanner.eof?

      parse_dst_tail(scanner, std_period)
    end

    def self.parse_dst_tail(scanner, std_period)
      dst_abbr = scanner.read_name
      dst_offset = scanner.eof? || scanner.peek == 44 ? std_period.offset + 3_600 : scanner.read_signed_offset(invert: true)
      dst_period = Period.new(dst_offset, true, dst_abbr)
      return new(std_period, dst_period, nil, nil) if scanner.eof?

      raise InvalidTzfile, "expected comma before POSIX DST rules" unless scanner.consume(44) # ,

      start_rule = scanner.read_rule
      raise InvalidTzfile, "expected comma between POSIX DST rules" unless scanner.consume(44) # ,

      end_rule = scanner.read_rule
      raise InvalidTzfile, "trailing characters in POSIX TZ rule" unless scanner.eof?

      new(std_period, dst_period, start_rule, end_rule)
    end

    def initialize(std_period, dst_period, start_rule, end_rule)
      @std_period = std_period
      @dst_period = dst_period
      @start_rule = start_rule
      @end_rule = end_rule
    end

    def dst_rules? = !@dst_period.nil? && !@start_rule.nil? && !@end_rule.nil?

    def period_at(utc_sec)
      return @std_period unless dst_rules?

      ts_list = []
      dst_flags = []
      collect_year_window(Calendar.year_from_epoch(utc_sec), ts_list, dst_flags)
      active_dst = false
      i = 0
      while i < ts_list.length
        break if ts_list[i] > utc_sec

        active_dst = dst_flags[i]
        i += 1
      end
      active_dst ? @dst_period : @std_period
    end

    # Appends sorted transitions (timestamp, to_dst flag) for [year - 1, year, year + 1].
    def collect_year_window(year, ts_list, dst_flags)
      return nil unless dst_rules?

      raw_ts = []
      raw_dst = []
      (year - 1).upto(year + 1) do |yr|
        raw_ts << @start_rule.transition_utc(yr, @std_period.offset)
        raw_dst << true
        raw_ts << @end_rule.transition_utc(yr, @dst_period.offset)
        raw_dst << false
      end
      sort_pairs(raw_ts, raw_dst, ts_list, dst_flags)
      nil
    end

    private

    def sort_pairs(raw_ts, raw_dst, ts_list, dst_flags)
      used = Array.new(raw_ts.length, 0)
      raw_ts.length.times do
        best = pick_earliest(raw_ts, raw_dst, used)
        used[best] = 1
        ts_list << raw_ts[best]
        dst_flags << raw_dst[best]
      end
    end

    def pick_earliest(raw_ts, raw_dst, used)
      best = -1
      i = 0
      while i < raw_ts.length
        best = i if used[i].zero? && (best == -1 || earlier?(raw_ts[i], raw_dst[i], raw_ts[best], raw_dst[best]))
        i += 1
      end
      best
    end

    # When start and end coincide (permanent DST), place std before dst so dst wins.
    def earlier?(ts_a, dst_a, ts_b, dst_b)
      return true if ts_a < ts_b
      return false if ts_a > ts_b

      !dst_a && dst_b
    end
  end
end
