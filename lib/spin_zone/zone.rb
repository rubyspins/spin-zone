# strict: true

module SpinZone
  # One loaded IANA time zone: binary-search TZif transitions plus POSIX TZ footer rules.
  class Zone
    SEARCH_WINDOW = 86_400
    AMBIGUOUS_POLICIES = %i[raise first last].freeze
    NONEXISTENT_POLICIES = %i[raise next shift].freeze

    attr_reader :name

    def initialize(name, transitions, type_indices, table, footer)
      @name = name
      @transitions = transitions
      @type_indices = type_indices
      @table = table
      @footer = footer
    end

    def period_at(utc_time) = period_at_sec(to_epoch_sec(utc_time))
    def offset_at(utc_time) = period_at_sec(to_epoch_sec(utc_time)).offset
    def dst?(utc_time) = period_at_sec(to_epoch_sec(utc_time)).dst?
    def abbreviation(utc_time) = period_at_sec(to_epoch_sec(utc_time)).abbreviation

    # Converts a UTC Time (or epoch seconds) into a Time at the same instant with this
    # zone's UTC offset applied.
    def utc_to_local(utc_time)
      time = coerce_utc_time(utc_time)
      time.getlocal(period_at_sec(time.to_i).offset)
    end

    # Converts a local wall-clock date/time in this zone into a UTC Time.
    # - dst: nil | true | false (disambiguates fall-back duplicates when set)
    # - ambiguous: :raise | :first | :last
    # - nonexistent: :raise | :next | :shift
    def local_to_utc(year, month, day, hour = 0, min = 0, sec = 0, dst: nil, ambiguous: :raise, nonexistent: :raise)
      validate_policies(ambiguous, nonexistent)
      wall_sec = Calendar.epoch_seconds(year, month, day, hour, min, sec)
      matches = matching_utc_seconds(wall_sec)
      return Time.at(matches[0]).utc if matches.length == 1
      return resolve_ambiguous(wall_sec, matches, dst, ambiguous) if matches.length > 1

      resolve_nonexistent(wall_sec, nonexistent)
    end

    # First UTC instant of the given local calendar day (inclusive).
    def day_start(year, month, day) = local_to_utc(year, month, day, 0, 0, 0, ambiguous: :first, nonexistent: :next)

    # Last whole second of the given local calendar day in UTC (inclusive).
    def day_end(year, month, day)
      next_date = Calendar.next_day(year, month, day)
      next_start = day_start(next_date[0], next_date[1], next_date[2])
      Time.at(next_start.to_i - 1).utc
    end

    # Half-open UTC range [start, next_day_start) for exact SQL >= / < queries.
    def day_range(year, month, day)
      next_date = Calendar.next_day(year, month, day)
      [day_start(year, month, day), day_start(next_date[0], next_date[1], next_date[2])]
    end

    def period_at_sec(utc_sec)
      count = @transitions.length
      if count.zero?
        return @footer.nil? ? @table.period_at(0) : @footer.period_at(utc_sec)
      end
      return @table.period_at(0) if utc_sec < @transitions[0]

      if utc_sec >= @transitions[-1]
        return @footer.period_at(utc_sec) unless @footer.nil?

        return @table.period_at(@type_indices[-1])
      end
      @table.period_at(@type_indices[find_transition_index(utc_sec)])
    end

    private

    # On every call, so a misspelled policy doesn't wait for the hour the clocks change.
    def validate_policies(ambiguous, nonexistent)
      raise ArgumentError, "invalid ambiguous policy: #{ambiguous.inspect}" unless AMBIGUOUS_POLICIES.include?(ambiguous)
      raise ArgumentError, "invalid nonexistent policy: #{nonexistent.inspect}" unless NONEXISTENT_POLICIES.include?(nonexistent)

      nil
    end

    def to_epoch_sec(utc_time) = coerce_utc_time(utc_time).to_i

    def coerce_utc_time(utc_time)
      case utc_time
      when Time, Integer then Time.at(utc_time).utc
      else raise ArgumentError, "expected Time or Integer"
      end
    end

    def find_transition_index(utc_sec)
      low = 0
      high = @transitions.length - 1
      while low < high
        mid = (low + high + 1) / 2
        if @transitions[mid] <= utc_sec
          low = mid
        else
          high = mid - 1
        end
      end
      low
    end

    def matching_utc_seconds(wall_sec)
      candidate_offsets = collect_candidate_offsets(wall_sec)
      candidate_offsets.sort!
      matches = []
      i = candidate_offsets.length - 1
      while i >= 0
        off = candidate_offsets[i]
        if i == candidate_offsets.length - 1 || off != candidate_offsets[i + 1]
          utc_sec = wall_sec - off
          matches << utc_sec if period_at_sec(utc_sec).offset == off
        end
        i -= 1
      end
      matches
    end

    def collect_candidate_offsets(wall_sec)
      low = wall_sec - SEARCH_WINDOW
      high = wall_sec + SEARCH_WINDOW
      offsets = [period_at_sec(low).offset, period_at_sec(wall_sec).offset, period_at_sec(high).offset]
      trans = transitions_in_window(low, high)
      i = 0
      while i < trans.length
        ts = trans[i]
        offsets << period_at_sec(ts - 1).offset
        offsets << period_at_sec(ts).offset
        i += 1
      end
      offsets
    end

    def transitions_in_window(low, high)
      found = []
      collect_table_transitions(low, high, found)
      collect_footer_transitions(low, high, found)
      found.sort!
      found
    end

    def collect_table_transitions(low, high, found)
      return if @transitions.empty? || high < @transitions[0] || low > @transitions[-1]

      idx = low < @transitions[0] ? 0 : find_transition_index(low)
      while idx < @transitions.length
        ts = @transitions[idx]
        break if ts > high

        found << ts if ts >= low
        idx += 1
      end
    end

    def collect_footer_transitions(low, high, found)
      return if @footer.nil? || !@footer.dst_rules?

      last_table = @transitions.empty? ? nil : @transitions[-1]
      return if !last_table.nil? && high < last_table

      ts_list = []
      dst_flags = []
      @footer.collect_year_window(Calendar.year_from_epoch(low + SEARCH_WINDOW), ts_list, dst_flags)
      ts_list.each { |ts| found << ts if in_footer_window?(ts, low, high, last_table) }
    end

    def in_footer_window?(timestamp, low, high, last_table) = timestamp >= low && timestamp <= high && (last_table.nil? || timestamp >= last_table)

    def resolve_ambiguous(wall_sec, matches, dst, policy)
      unless dst.nil?
        filtered = matches.select { |u| period_at_sec(u).dst? == dst }
        return Time.at(filtered[0]).utc if filtered.length == 1
      end
      raise AmbiguousTime, "#{@name}: local time #{format_wall(wall_sec)} is ambiguous" if policy == :raise

      Time.at(policy == :first ? matches[0] : matches[-1]).utc
    end

    def resolve_nonexistent(wall_sec, policy)
      raise NonexistentTime, "#{@name}: local time #{format_wall(wall_sec)} does not exist" if policy == :raise

      resolve_gap(wall_sec, policy)
    end

    def resolve_gap(wall_sec, policy)
      trans = transitions_in_window(wall_sec - SEARCH_WINDOW, wall_sec + SEARCH_WINDOW)
      i = 0
      while i < trans.length
        ts = trans[i]
        before_off = period_at_sec(ts - 1).offset
        after_off = period_at_sec(ts).offset
        if wall_sec >= ts + before_off && wall_sec < ts + after_off
          return Time.at(policy == :next ? ts : wall_sec - before_off).utc
        end

        i += 1
      end
      raise NonexistentTime, "#{@name}: local time #{format_wall(wall_sec)} does not exist"
    end

    def format_wall(wall_sec) = Time.at(wall_sec).utc.strftime("%Y-%m-%d %H:%M:%S")
  end
end
