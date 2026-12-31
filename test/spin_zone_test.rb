# SpinZone parity test: TZif parsing, POSIX TZ footer rules, UTC <-> local,
# ambiguous & nonexistent local times, day bounds, safe zone name validation,
# missing tzdata, and symlink escape protection. Identical on CRuby and Spinel.
require "fileutils"
require "spin_zone"

STATE = { failures: 0 }

def check(label, actual, expected)
  ok = actual == expected
  STATE[:failures] += 1 unless ok
  suffix = ok ? nil : "\n     expected: #{expected}"
  puts "#{ok ? "ok  " : "FAIL"} #{label}: #{actual}#{suffix}"
end

def fmt(time) = time.strftime("%Y-%m-%dT%H:%M:%S%:z")
def fmt_utc(time) = time.utc.strftime("%Y-%m-%dT%H:%M:%SZ")

# Builds a minimal valid TZif v2 binary with given 64-bit transitions and POSIX footer.
def build_tzif_v2(transitions, indices, ttinfos, abbrs, footer)
  abbr_blob = "#{abbrs.join("\0")}\0"
  v1_header = ["TZif", "2", "\0" * 15, 0, 0, 0, 0, 1, 4].pack("a4a1a15N6")
  v1_body = [0, 0, 0].pack("l>CC") + "UTC\0"
  v2_header = ["TZif", "2", "\0" * 15, 0, 0, 0, transitions.length, ttinfos.length, abbr_blob.bytesize].pack("a4a1a15N6")
  t_bytes = transitions.pack("q>*")
  i_bytes = indices.pack("C*")
  info_bytes = ttinfos.map { |off, dst, idx| [off, dst ? 1 : 0, idx].pack("l>CC") }.join
  tail = footer.nil? ? "" : "\n#{footer}\n"
  "#{v1_header}#{v1_body}#{v2_header}#{t_bytes}#{i_bytes}#{info_bytes}#{abbr_blob}#{tail}"
end

def check_core_zones
  check("zoneinfo_dir exists", Dir.exist?(SpinZone.zoneinfo_dir), true)
  utc = SpinZone.get("UTC")
  t_winter = Time.utc(2026, 1, 15, 12, 0, 0)
  t_summer = Time.utc(2026, 7, 15, 12, 0, 0)
  check("UTC winter", "#{fmt(utc.utc_to_local(t_winter))} #{utc.period_at(t_winter)}", "2026-01-15T12:00:00+00:00 +00:00 UTC")

  chi = SpinZone.get("America/Chicago")
  check("Chicago winter 2026", "#{fmt(chi.utc_to_local(t_winter))} #{chi.period_at(t_winter)}",
    "2026-01-15T06:00:00-06:00 -06:00 CST")
  check("Chicago summer 2026", "#{fmt(chi.utc_to_local(t_summer))} #{chi.period_at(t_summer)}",
    "2026-07-15T07:00:00-05:00 -05:00 CDT (DST)")

  kyiv = SpinZone.get("Europe/Kyiv")
  check("Kyiv winter 2026", "#{fmt(kyiv.utc_to_local(t_winter))} #{kyiv.period_at(t_winter)}",
    "2026-01-15T14:00:00+02:00 +02:00 EET")
  check("Kyiv summer 2026", "#{fmt(kyiv.utc_to_local(t_summer))} #{kyiv.period_at(t_summer)}",
    "2026-07-15T15:00:00+03:00 +03:00 EEST (DST)")

  tokyo = SpinZone.get("Asia/Tokyo")
  check("Tokyo winter/summer", "#{fmt(tokyo.utc_to_local(t_winter))} | #{fmt(tokyo.utc_to_local(t_summer))} | dst=#{tokyo.dst?(t_summer)}",
    "2026-01-15T21:00:00+09:00 | 2026-07-15T21:00:00+09:00 | dst=false")

  syd = SpinZone.get("Australia/Sydney")
  check("Sydney southern hemisphere DST",
    "jan=#{syd.period_at(t_winter)} | jul=#{syd.period_at(t_summer)}",
    "jan=+11:00 AEDT (DST) | jul=+10:00 AEST")

  lord = SpinZone.get("Australia/Lord_Howe")
  check("Lord Howe half-hour DST",
    "jan=#{lord.offset_at(t_winter)} dst=#{lord.dst?(t_winter)} | jul=#{lord.offset_at(t_summer)} dst=#{lord.dst?(t_summer)}",
    "jan=39600 dst=true | jul=37800 dst=false")

  chatham = SpinZone.get("Pacific/Chatham")
  check("Chatham 45-min offset",
    "jan=#{chatham.period_at(t_winter).format_offset} | jul=#{chatham.period_at(t_summer).format_offset}",
    "jan=+13:45 | jul=+12:45")

  gmt5 = SpinZone.get("Etc/GMT+5")
  check("Etc/GMT+5 sign convention", "#{gmt5.offset_at(t_winter)} #{gmt5.abbreviation(t_winter)}", "-18000 -05")
end

def check_future_posix_footer
  chi = SpinZone.get("America/Chicago")
  # 2060: spring forward Mar 14 (2nd Sunday) at 02:00 CST = 08:00 UTC; fall back Nov 7 (1st Sunday) at 02:00 CDT = 07:00 UTC
  before_spring = Time.utc(2060, 3, 14, 7, 59, 59)
  at_spring = Time.utc(2060, 3, 14, 8, 0, 0)
  before_fall = Time.utc(2060, 11, 7, 6, 59, 59)
  at_fall = Time.utc(2060, 11, 7, 7, 0, 0)
  check("Chicago 2060 spring transition (POSIX footer)",
    "#{fmt(chi.utc_to_local(before_spring))} -> #{fmt(chi.utc_to_local(at_spring))}",
    "2060-03-14T01:59:59-06:00 -> 2060-03-14T03:00:00-05:00")
  check("Chicago 2060 fall transition (POSIX footer)",
    "#{fmt(chi.utc_to_local(before_fall))} -> #{fmt(chi.utc_to_local(at_fall))}",
    "2060-11-07T01:59:59-05:00 -> 2060-11-07T01:00:00-06:00")

  # 2099: spring forward Mar 8, fall back Nov 1
  check("Chicago 2099 summer & winter",
    "#{chi.offset_at(Time.utc(2099, 7, 1, 12, 0, 0))} / #{chi.offset_at(Time.utc(2099, 1, 1, 12, 0, 0))}",
    "-18000 / -21600")

  # 2099 Sydney (southern hemisphere POSIX footer)
  syd = SpinZone.get("Australia/Sydney")
  check("Sydney 2099 southern POSIX footer",
    "jan=#{syd.offset_at(Time.utc(2099, 1, 15, 12, 0, 0))} jul=#{syd.offset_at(Time.utc(2099, 7, 15, 12, 0, 0))}",
    "jan=39600 jul=36000")
end

def check_local_to_utc
  chi = SpinZone.get("America/Chicago")
  check("local_to_utc winter", fmt_utc(chi.local_to_utc(2026, 1, 15, 6, 30, 0)), "2026-01-15T12:30:00Z")
  check("local_to_utc summer", fmt_utc(chi.local_to_utc(2026, 7, 15, 7, 30, 0)), "2026-07-15T12:30:00Z")

  # Spring forward gap: 2026-03-08 02:30 does not exist in America/Chicago (jumps 02:00 CST -> 03:00 CDT = 08:00 UTC)
  gap_err = begin
    chi.local_to_utc(2026, 3, 8, 2, 30, 0)
    "none"
  rescue SpinZone::NonexistentTime => e
    e.class.name
  end
  check("nonexistent default raises", gap_err, "SpinZone::NonexistentTime")
  check("nonexistent :next", fmt_utc(chi.local_to_utc(2026, 3, 8, 2, 30, 0, nonexistent: :next)), "2026-03-08T08:00:00Z")
  check("nonexistent :shift", fmt_utc(chi.local_to_utc(2026, 3, 8, 2, 30, 0, nonexistent: :shift)), "2026-03-08T08:30:00Z")

  # Fall back fold: 2026-11-01 01:30 occurs twice (06:30 UTC in CDT, 07:30 UTC in CST)
  fold_err = begin
    chi.local_to_utc(2026, 11, 1, 1, 30, 0)
    "none"
  rescue SpinZone::AmbiguousTime => e
    e.class.name
  end
  check("ambiguous default raises", fold_err, "SpinZone::AmbiguousTime")
  check("ambiguous dst: true", fmt_utc(chi.local_to_utc(2026, 11, 1, 1, 30, 0, dst: true)), "2026-11-01T06:30:00Z")
  check("ambiguous dst: false", fmt_utc(chi.local_to_utc(2026, 11, 1, 1, 30, 0, dst: false)), "2026-11-01T07:30:00Z")
  check("ambiguous :first / :last",
    "#{fmt_utc(chi.local_to_utc(2026, 11, 1, 1, 30, 0, ambiguous: :first))} | #{fmt_utc(chi.local_to_utc(2026, 11, 1, 1, 30, 0, ambiguous: :last))}",
    "2026-11-01T06:30:00Z | 2026-11-01T07:30:00Z")

  # Future gap and fold via POSIX footer (2060)
  check("future 2060 gap :next", fmt_utc(chi.local_to_utc(2060, 3, 14, 2, 30, 0, nonexistent: :next)), "2060-03-14T08:00:00Z")
  check("future 2060 fold dst: true/false",
    "#{fmt_utc(chi.local_to_utc(2060, 11, 7, 1, 30, 0, dst: true))} | #{fmt_utc(chi.local_to_utc(2060, 11, 7, 1, 30, 0, dst: false))}",
    "2060-11-07T06:30:00Z | 2060-11-07T07:30:00Z")
end

def check_day_bounds
  chi = SpinZone.get("America/Chicago")
  normal = chi.day_range(2026, 1, 15)
  spring = chi.day_range(2026, 3, 8)
  fall = chi.day_range(2026, 11, 1)
  check("Chicago normal day",
    "#{fmt_utc(normal[0])}..#{fmt_utc(chi.day_end(2026, 1, 15))} len=#{normal[1].to_i - normal[0].to_i}",
    "2026-01-15T06:00:00Z..2026-01-16T05:59:59Z len=86400")
  check("Chicago 23h spring day",
    "#{fmt_utc(spring[0])}..#{fmt_utc(chi.day_end(2026, 3, 8))} len=#{spring[1].to_i - spring[0].to_i}",
    "2026-03-08T06:00:00Z..2026-03-09T04:59:59Z len=82800")
  check("Chicago 25h fall day",
    "#{fmt_utc(fall[0])}..#{fmt_utc(chi.day_end(2026, 11, 1))} len=#{fall[1].to_i - fall[0].to_i}",
    "2026-11-01T05:00:00Z..2026-11-02T05:59:59Z len=90000")

  # Midnight DST transitions (synthetic CST5CDT,M3.2.0/0,M11.1.0/1: jumps 00:00 -> 01:00, folds 01:00 -> 00:00)
  mid = SpinZone.parse(build_tzif_v2([], [], [[-18_000, false, 0]], ["CST"], "CST5CDT,M3.2.0/0,M11.1.0/1"), name: "Synthetic/Midnight")
  mid_spring = mid.day_range(2026, 3, 8)
  mid_fall = mid.day_range(2026, 11, 1)
  check("midnight spring-forward day",
    "#{fmt(mid.utc_to_local(mid_spring[0]))} len=#{mid_spring[1].to_i - mid_spring[0].to_i}",
    "2026-03-08T01:00:00-04:00 len=82800")
  check("midnight fall-back day",
    "#{fmt(mid.utc_to_local(mid_fall[0]))} len=#{mid_fall[1].to_i - mid_fall[0].to_i}",
    "2026-11-01T00:00:00-04:00 len=90000")
end

def check_synthetic_tzif_and_posix_rules
  # Jn rule (never counts Feb 29): J60 is Mar 1 in both non-leap (2026) and leap (2028) years
  j_bytes = build_tzif_v2([], [], [[0, false, 0]], ["STD"], "STD0DST-1,J60/2,J300/2")
  j_zone = SpinZone.parse(j_bytes, name: "Synthetic/J")
  check("Jn rule leap vs non-leap Mar 1",
    "2026=#{j_zone.dst?(Time.utc(2026, 3, 1, 1, 59, 59))}->#{j_zone.dst?(Time.utc(2026, 3, 1, 2, 0, 0))} | " \
    "2028=#{j_zone.dst?(Time.utc(2028, 3, 1, 1, 59, 59))}->#{j_zone.dst?(Time.utc(2028, 3, 1, 2, 0, 0))}",
    "2026=false->true | 2028=false->true")

  # Zero-based n rule (counts Feb 29): day 59 is Mar 1 in 2026, Feb 29 in 2028
  n_bytes = build_tzif_v2([], [], [[0, false, 0]], ["STD"], "STD0DST-1,59/2,300/2")
  n_zone = SpinZone.parse(n_bytes, name: "Synthetic/N")
  check("n rule leap vs non-leap",
    "2026=#{n_zone.dst?(Time.utc(2026, 3, 1, 2, 0, 0))} | 2028_feb29=#{n_zone.dst?(Time.utc(2028, 2, 29, 2, 0, 0))}",
    "2026=true | 2028_feb29=true")

  # TZif v3 negative /time (<-02>2<-01>,M3.5.0/-1,M10.5.0/0 like America/Nuuk) and >=24h /time (like Asia/Jerusalem M3.4.4/26)
  neg_bytes = build_tzif_v2([], [], [[-7_200, false, 0]], ["-02"], "<-02>2<-01>,M3.5.0/-1,M10.5.0/0")
  neg_zone = SpinZone.parse(neg_bytes, name: "Synthetic/NegTime")
  check("TZif v3 negative /time",
    "#{neg_zone.offset_at(Time.utc(2039, 3, 27, 0, 59, 59))}->#{neg_zone.offset_at(Time.utc(2039, 3, 27, 1, 0, 0))}",
    "-7200->-3600")

  over24_bytes = build_tzif_v2([], [], [[7_200, false, 0]], ["IST"], "IST-2IDT,M3.4.4/26,M10.5.0")
  over24_zone = SpinZone.parse(over24_bytes, name: "Synthetic/Over24")
  # 2039 Mar 4th Thursday is Mar 24; +26h = Mar 25 02:00 IST = Mar 25 00:00 UTC
  check("TZif v3 >24h /time",
    "#{over24_zone.offset_at(Time.utc(2039, 3, 24, 23, 59, 59))}->#{over24_zone.offset_at(Time.utc(2039, 3, 25, 0, 0, 0))}",
    "7200->10800")
end

def check_safety_and_errors
  bad_names = ["", "../../etc/passwd", "/etc/passwd", "America//Chicago", "America/./Chicago",
               "America\\Chicago", "UTC\0", "-UTC", "zone.tab", "posixrules", nil]
  rejected = bad_names.all? { |name| !SpinZone.valid_name?(name) }
  check("unsafe names rejected by valid_name?", rejected, true)

  traversal = begin
    SpinZone.get("../../etc/passwd")
    "allowed"
  rescue SpinZone::InvalidZoneName => e
    e.class.name
  end
  check("path traversal raises InvalidZoneName", traversal, "SpinZone::InvalidZoneName")

  unknown = begin
    SpinZone.get("Mars/Olympus")
    "found"
  rescue SpinZone::UnknownZone => e
    e.class.name
  end
  check("unknown zone raises UnknownZone", unknown, "SpinZone::UnknownZone")

  missing = begin
    SpinZone.get("UTC", dir: "/nonexistent/spin-zone-tzdata")
    "found"
  rescue SpinZone::MissingTzdata => e
    e.class.name
  end
  check("missing tzdata raises MissingTzdata", missing, "SpinZone::MissingTzdata")

  corrupt = begin
    SpinZone.parse("not a tzif file", name: "Bad")
    "parsed"
  rescue SpinZone::InvalidTzfile => e
    e.class.name
  end
  check("corrupt TZif raises InvalidTzfile", corrupt, "SpinZone::InvalidTzfile")

  check_symlink_escape
  check_invalid_calendar_args
end

def check_symlink_escape
  dir = "build/tz-escape-test-#{Process.pid}"
  FileUtils.mkdir_p(dir)
  outside = File.expand_path("#{dir}/../outside-#{Process.pid}.tz")
  File.write(outside, "TZif")
  File.symlink(outside, "#{dir}/Escape")
  result = begin
    SpinZone.get("Escape", dir:)
    "allowed"
  rescue SpinZone::InvalidZoneName => e
    e.class.name
  ensure
    FileUtils.rm_rf(dir)
    FileUtils.rm_f(outside)
  end
  check("symlink escape raises InvalidZoneName", result, "SpinZone::InvalidZoneName")
end

def check_invalid_calendar_args
  utc = SpinZone.get("UTC")
  bad = [
    invalid_utc_call(utc, 2026, 2, 29, 0),
    invalid_utc_call(utc, 2026, 13, 1, 0),
    invalid_utc_call(utc, 2026, 1, 1, 24)
  ]
  check("invalid calendar dates raise ArgumentError", bad.join(","), "ArgumentError,ArgumentError,ArgumentError")
end

def invalid_utc_call(zone, year, month, day, hour)
  zone.local_to_utc(year, month, day, hour, 0, 0)
  "ok"
rescue ArgumentError
  "ArgumentError"
end

def check_policies_and_old_dates
  zone = SpinZone.get("America/Chicago")
  check("a misspelled policy raises on any day", [policy_error(zone, :frist, :raise), policy_error(zone, :raise, :skip)].join(","),
    "invalid ambiguous policy: :frist,invalid nonexistent policy: :skip")
  days = [[-2, 3, 1], [-401, 2, 28], [0, 1, 1], [1969, 12, 31]].map { |y, m, d| SpinZone::Calendar.days_from_civil(y, m, d) }
  check("days before the epoch and year 0", days.map { |day| SpinZone::Calendar.civil_from_days(day).join("-") }.join(","),
    "-2-3-1,-401-2-28,0-1-1,1969-12-31")
  check("years before the epoch", [-1, -86_400, -31_536_000, -31_536_001].map { |sec| SpinZone::Calendar.year_from_epoch(sec) }.join(","),
    "1969,1969,1969,1968")
end

def policy_error(zone, ambiguous, nonexistent)
  zone.local_to_utc(2026, 5, 1, ambiguous:, nonexistent:)
  "ok"
rescue ArgumentError => e
  e.message
end

def check_leap_second_file
  head = "TZif2".b + ("\0" * 15).b
  types = [0].pack("N") + "\0\0UTC\0".b
  bytes = head + [0, 0, 0, 0, 1, 4].pack("N6") + types + head + [0, 0, 1, 0, 1, 4].pack("N6") + types + [0, 78_796_800, 1].pack("N3") + "\nUTC0\n".b
  SpinZone.parse(bytes, name: "right/UTC")
  check("a file with leap seconds", "ok", "InvalidTzfile")
rescue SpinZone::InvalidTzfile => e
  check("a file with leap seconds", e.message, "right/UTC: counts leap seconds, which Time does not")
end

check_core_zones
check_policies_and_old_dates
check_leap_second_file
check_future_posix_footer
check_local_to_utc
check_day_bounds
check_synthetic_tzif_and_posix_rules
check_safety_and_errors
puts(STATE[:failures].zero? ? "all checks pass" : "#{STATE[:failures]} checks failed")
exit(STATE[:failures].zero? ? 0 : 1)
