# strict: true

# SpinZone: IANA time zones for CRuby and native Spinel programs using system TZif
# zoneinfo files and POSIX TZ footer rules. Zero runtime dependencies.
require_relative "spin_zone/version"
require_relative "spin_zone/errors"
require_relative "spin_zone/period"
require_relative "spin_zone/calendar"
require_relative "spin_zone/posix_rule"
require_relative "spin_zone/tzif"
require_relative "spin_zone/locator"
require_relative "spin_zone/zone"

module SpinZone
  def self.get(name, dir: nil)
    path = Locator.resolve_path(name, dir)
    load_file(path, name: String(name))
  end

  def self.load_file(path, name: "custom") = TZif.parse(File.binread(path), name)
  def self.parse(bytes, name: "custom") = TZif.parse(bytes, name)
  def self.zoneinfo_dir(dir = nil) = Locator.zoneinfo_dir(dir)
  def self.valid_name?(name) = Locator.valid_name?(name)
end
