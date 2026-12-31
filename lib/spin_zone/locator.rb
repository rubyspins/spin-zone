# strict: true

module SpinZone
  # Safe IANA zone-name validation and system zoneinfo file lookup.
  module Locator
    DEFAULT_DIRS = [
      "/usr/share/zoneinfo",
      "/usr/share/lib/zoneinfo",
      "/etc/zoneinfo",
      "/var/db/timezone/zoneinfo"
    ].freeze

    METADATA_NAMES = %w[
      +VERSION README SECURITY iso3166.tab leap-seconds.list leapseconds
      localtime posixrules tzdata.zi zone.tab zone1970.tab
    ].freeze

    MAX_NAME_BYTES = 255

    def self.valid_name?(name)
      case name
      when String then valid_name_str?(String(name))
      else false
      end
    end

    def self.valid_name_str?(name)
      len = name.bytesize
      return false if len.zero? || len > MAX_NAME_BYTES
      return false if name.start_with?("/", "-", "+") || name.end_with?("/")
      return false if METADATA_NAMES.include?(name)

      valid_segments?(name)
    end

    def self.zoneinfo_dir(explicit = nil)
      unless explicit.nil?
        raise MissingTzdata, "zoneinfo directory not found: #{explicit}" unless Dir.exist?(explicit)

        return explicit
      end
      env_dir = ENV.fetch("TZDIR", "")
      unless env_dir.empty?
        raise MissingTzdata, "TZDIR directory not found: #{env_dir}" unless Dir.exist?(env_dir)

        return env_dir
      end
      DEFAULT_DIRS.each { |dir| return dir if Dir.exist?(dir) }
      raise MissingTzdata, "no zoneinfo directory found (install tzdata or set TZDIR)"
    end

    def self.resolve_path(name, dir = nil)
      raise InvalidZoneName, "invalid time zone name: #{name}" unless valid_name?(name)

      base = File.realpath(zoneinfo_dir(dir))
      candidate = File.join(base, String(name))
      raise UnknownZone, "unknown time zone: #{name}" unless File.file?(candidate)

      real = File.realpath(candidate)
      prefix = base.end_with?("/") ? base : "#{base}/"
      raise InvalidZoneName, "time zone escapes zoneinfo directory: #{name}" unless real.start_with?(prefix)

      real
    end

    def self.valid_segments?(name)
      segments = name.split("/", -1)
      i = 0
      while i < segments.length
        seg = segments[i]
        return false if seg.empty? || seg == "." || seg == ".."
        return false unless valid_segment_bytes?(seg)

        i += 1
      end
      true
    end

    def self.valid_segment_bytes?(segment)
      i = 0
      len = segment.bytesize
      while i < len
        return false unless allowed_byte?(segment.getbyte(i))

        i += 1
      end
      true
    end

    PUNCT_BYTES = [43, 45, 46, 95].freeze # + - . _

    def self.allowed_byte?(byte) = digit_or_upper?(byte) || lower?(byte) || PUNCT_BYTES.include?(byte)
    def self.digit_or_upper?(byte) = (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90)
    def self.lower?(byte) = byte >= 97 && byte <= 122
  end
end
