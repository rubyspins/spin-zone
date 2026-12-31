# strict: true

module SpinZone
  # Pure integer civil-calendar calculations (Howard Hinnant's algorithms).
  # Identical results on CRuby and Spinel across all 64-bit years without allocating Time.
  module Calendar
    SECONDS_PER_DAY = 86_400
    MONTH_DAYS = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31].freeze

    def self.leap_year?(year) = ((year % 4).zero? && !(year % 100).zero?) || (year % 400).zero?

    def self.days_in_month(year, month)
      return 29 if month == 2 && leap_year?(year)

      MONTH_DAYS[month]
    end

    # Days since 1970-01-01 (Unix epoch day 0).
    def self.days_from_civil(year, month, day)
      adj_year = month <= 2 ? year - 1 : year
      era = adj_year >= 0 ? adj_year / 400 : (adj_year - 399) / 400
      yoe = adj_year - (era * 400)
      doy = (((153 * (month + (month > 2 ? -3 : 9))) + 2) / 5) + day - 1
      doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy
      (era * 146_097) + doe - 719_468
    end

    # Returns [year, month, day] for days since 1970-01-01.
    def self.civil_from_days(days)
      shifted = days + 719_468
      era = shifted >= 0 ? shifted / 146_097 : (shifted - 146_096) / 146_097
      doe = shifted - (era * 146_097)
      yoe = (doe - (doe / 1_460) + (doe / 36_524) - (doe / 146_096)) / 365
      doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100))
      civil_from_doy(yoe + (era * 400), doy)
    end

    def self.civil_from_doy(year, doy)
      mp = ((5 * doy) + 2) / 153
      day = doy - (((153 * mp) + 2) / 5) + 1
      month = mp + (mp < 10 ? 3 : -9)
      year += 1 if month <= 2
      [year, month, day]
    end

    # Returns the UTC year for a Unix epoch second.
    def self.year_from_epoch(sec)
      days = sec >= 0 ? sec / SECONDS_PER_DAY : ((sec + 1) / SECONDS_PER_DAY) - 1
      civil_from_days(days)[0]
    end

    # 0 = Sunday .. 6 = Saturday.
    def self.weekday_from_days(days) = (days + 4) % 7

    def self.epoch_seconds(year, month, day, hour, min, sec)
      validate_date(year, month, day)
      validate_time(hour, min, sec)
      (days_from_civil(year, month, day) * SECONDS_PER_DAY) + (hour * 3_600) + (min * 60) + sec
    end

    def self.next_day(year, month, day)
      validate_date(year, month, day)
      civil_from_days(days_from_civil(year, month, day) + 1)
    end

    def self.validate_date(year, month, day)
      raise ArgumentError, "month out of range: #{month}" if month < 1 || month > 12

      max_day = days_in_month(year, month)
      raise ArgumentError, "day out of range: #{day} for #{year}-#{month}" if day < 1 || day > max_day

      nil
    end

    def self.validate_time(hour, min, sec)
      raise ArgumentError, "hour out of range: #{hour}" if hour < 0 || hour > 23
      raise ArgumentError, "minute out of range: #{min}" if min < 0 || min > 59
      raise ArgumentError, "second out of range: #{sec}" if sec < 0 || sec > 59

      nil
    end
  end
end
