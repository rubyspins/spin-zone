# Exhaustive TZif cross-check binary: reads "zone|epoch" pairs from a manifest file
# and prints "zone|epoch|offset|dst|abbr|local_iso" for each line, so bin/check_tz
# compares CRuby TZ, CRuby SpinZone, and native Spinel SpinZone across every zone and
# every transition from 1970 to 2100.
require "spin_zone"

manifest = ARGV.fetch(0)
cache = {}

File.readlines(manifest, chomp: true).each do |line|
  next if line.empty?

  parts = line.split("|", 2)
  name = parts[0]
  sec = parts[1].to_i
  zone = cache[name]
  if zone.nil?
    zone = SpinZone.get(name)
    cache[name] = zone
  end
  period = zone.period_at(sec)
  local = zone.utc_to_local(sec)
  puts "#{name}|#{sec}|#{period.offset}|#{period.dst?}|#{period.abbreviation}|#{local.strftime("%Y-%m-%dT%H:%M:%S%:z")}"
end
