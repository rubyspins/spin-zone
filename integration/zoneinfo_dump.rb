# zoneinfo_dump.rb PART PARTS prints what spin-zone says around every clock change from 1900 to 2100, in every zone, for
# integration/zoneinfo_compare.py to compare with Python's zoneinfo.
#   u|zone|epoch|offset|abbreviation          UTC to local
#   l|zone|wall time|first|last               local to UTC; a time that doesn't exist is shifted
require "spin_zone"

FROM = Time.utc(1900, 1, 1).to_i
TO = Time.utc(2101, 1, 1).to_i
STEP = 30 * 86_400
ORDINARY = [1950, 2026, 2099].map { |year| Time.utc(year, 6, 1).to_i }.freeze
AROUND = [-7_200, -3_600, -1_800, -1, 0, 1, 1_800, 3_600, 7_200].freeze

# Every change of offset, found by halving between two instants that differ.
def changes(zone)
  (FROM...TO).step(STEP).filter_map { |low| change_between(zone, low, low + STEP) if zone.offset_at(low) != zone.offset_at(low + STEP) }
end

def change_between(zone, left, right)
  before = zone.offset_at(left)
  while right - left > 1
    middle = (left + right) / 2
    zone.offset_at(middle) == before ? left = middle : right = middle
  end
  right
end

def dump(zone, sec)
  period = zone.period_at(sec)
  puts "u|#{zone.name}|#{sec}|#{period.offset}|#{period.abbreviation}"
  wall = Time.at(sec + period.offset).utc
  first, last = %i[first last].map do |ambiguous|
    zone.local_to_utc(wall.year, wall.month, wall.day, wall.hour, wall.min, wall.sec, ambiguous:, nonexistent: :shift).to_i
  end
  puts "l|#{zone.name}|#{wall.strftime("%Y-%m-%dT%H:%M:%S")}|#{first}|#{last}"
end

def dump_gap(zone, change)
  gap = zone.offset_at(change) - zone.offset_at(change - 1)
  return if gap <= 0

  wall = Time.at(change + zone.offset_at(change - 1) + (gap / 2)).utc
  shifted = zone.local_to_utc(wall.year, wall.month, wall.day, wall.hour, wall.min, wall.sec, nonexistent: :shift).to_i
  puts "g|#{zone.name}|#{wall.strftime("%Y-%m-%dT%H:%M:%S")}|#{shifted}|#{change}"
end

part, parts = ARGV.map(&:to_i)
dir = SpinZone.zoneinfo_dir
Dir.glob("**/*", base: dir).sort.each_with_index do |name, index|
  next unless index % parts == part

  path = File.join(dir, name)
  next if name.start_with?("posix/", "right/") || !SpinZone.valid_name?(name) || !File.file?(path)
  next unless File.binread(path, 4) == "TZif"

  zone = SpinZone.get(name)
  changes(zone).each do |change|
    AROUND.each { |seconds| dump(zone, change + seconds) }
    dump_gap(zone, change)
  end
  ORDINARY.each { |sec| dump(zone, sec) }
end
