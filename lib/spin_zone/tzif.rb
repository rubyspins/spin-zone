# strict: true

module SpinZone
  # Parallel unboxed arrays for TZif local-time types (offsets, DST flags, abbreviations).
  class TypeTable
    attr_reader :offsets, :dsts, :abbrs

    def initialize(offsets, dsts, abbrs)
      @offsets = offsets
      @dsts = dsts
      @abbrs = abbrs
    end

    def length = @offsets.length
    def period_at(index) = Period.new(@offsets[index], @dsts[index], @abbrs[index])
  end

  # Binary TZif v1/v2/v3/v4 parser (RFC 8536). Uses pure byte decoding for unboxed
  # Array[Integer] tables under Spinel --strict-rbs.
  module TZif
    MAGIC = "TZif"
    HEADER_SIZE = 44
    VERSIONS = [0, 50, 51, 52].freeze # \0, '2', '3', '4'
    INT32_SIGN = 2_147_483_648
    INT32_MOD = 4_294_967_296

    def self.parse(bytes, name)
      raise InvalidTzfile, "#{name}: too short for TZif header" if bytes.bytesize < HEADER_SIZE
      raise InvalidTzfile, "#{name}: missing TZif magic" unless bytes.byteslice(0, 4) == MAGIC

      version = bytes.getbyte(4)
      raise InvalidTzfile, "#{name}: unsupported TZif version #{version}" unless VERSIONS.include?(version)
      return parse_block(bytes, 0, 4, name, false) if version.zero?

      v2_offset = HEADER_SIZE + block_size(read_header(bytes, 0, name), 4)
      raise InvalidTzfile, "#{name}: missing v2 TZif header" if v2_offset + HEADER_SIZE > bytes.bytesize
      raise InvalidTzfile, "#{name}: invalid v2 TZif magic" unless bytes.byteslice(v2_offset, 4) == MAGIC

      parse_block(bytes, v2_offset, 8, name, true)
    end

    def self.read_header(bytes, offset, name)
      raise InvalidTzfile, "#{name}: truncated TZif header" if offset + HEADER_SIZE > bytes.bytesize

      counts = []
      6.times { |idx| counts << read_u32(bytes, offset + 20 + (idx * 4)) }
      raise InvalidTzfile, "#{name}: counts leap seconds, which Time does not" unless counts[2].zero?

      counts
    end

    def self.block_size(counts, time_bytes)
      (counts[3] * (time_bytes + 1)) + (counts[4] * 6) + counts[5] + (counts[2] * (time_bytes + 4)) + counts[1] + counts[0]
    end

    def self.parse_block(bytes, offset, time_bytes, name, has_footer)
      counts = read_header(bytes, offset, name)
      body_end = offset + HEADER_SIZE + block_size(counts, time_bytes)
      raise InvalidTzfile, "#{name}: truncated TZif body" if body_end > bytes.bytesize

      pos = offset + HEADER_SIZE
      time_cnt = counts[3]
      transitions = read_transitions(bytes, pos, time_cnt, time_bytes)
      type_indices = read_bytes(bytes, pos + (time_cnt * time_bytes), time_cnt)
      table = parse_type_table(bytes, pos + (time_cnt * (time_bytes + 1)), counts[4], counts[5], name)
      validate_indices(type_indices, table.length, name)
      Zone.new(name, transitions, type_indices, table, has_footer ? parse_footer(bytes, body_end, name) : nil)
    end

    def self.parse_type_table(bytes, pos, type_count, char_count, name)
      raise InvalidTzfile, "#{name}: TZif has no local time types" if type_count.zero?

      abbr_blob = bytes.byteslice(pos + (type_count * 6), char_count)
      raise InvalidTzfile, "#{name}: truncated abbreviations" if abbr_blob.nil?

      offsets = []
      dsts = []
      abbrs = []
      type_count.times do |idx|
        base = pos + (idx * 6)
        offsets << read_i32(bytes, base)
        dsts << (bytes.getbyte(base + 4) != 0)
        abbrs << read_cstring(abbr_blob, bytes.getbyte(base + 5), name)
      end
      TypeTable.new(offsets, dsts, abbrs)
    end

    def self.read_transitions(bytes, pos, count, time_bytes)
      result = []
      i = 0
      while i < count
        cursor = pos + (i * time_bytes)
        result << (time_bytes == 8 ? read_i64(bytes, cursor) : read_i32(bytes, cursor))
        i += 1
      end
      result
    end

    def self.read_bytes(bytes, pos, count)
      result = []
      i = 0
      while i < count
        result << bytes.getbyte(pos + i)
        i += 1
      end
      result
    end

    def self.read_u32(bytes, pos)
      (bytes.getbyte(pos) << 24) | (bytes.getbyte(pos + 1) << 16) | (bytes.getbyte(pos + 2) << 8) | bytes.getbyte(pos + 3)
    end

    def self.read_i32(bytes, pos)
      val = read_u32(bytes, pos)
      val >= INT32_SIGN ? val - INT32_MOD : val
    end

    def self.read_i64(bytes, pos) = (read_i32(bytes, pos) << 32) | read_u32(bytes, pos + 4)

    def self.read_cstring(blob, start, name)
      raise InvalidTzfile, "#{name}: abbreviation offset out of range" if start >= blob.bytesize

      stop = start
      stop += 1 while stop < blob.bytesize && blob.getbyte(stop) != 0
      blob.byteslice(start, stop - start)
    end

    def self.validate_indices(indices, type_count, name)
      i = 0
      while i < indices.length
        raise InvalidTzfile, "#{name}: transition type index out of range" if indices[i] >= type_count

        i += 1
      end
    end

    def self.parse_footer(bytes, start, name)
      return nil if start >= bytes.bytesize
      raise InvalidTzfile, "#{name}: expected newline before POSIX TZ footer" unless bytes.getbyte(start) == 10

      stop = start + 1
      stop += 1 while stop < bytes.bytesize && bytes.getbyte(stop) != 10
      raise InvalidTzfile, "#{name}: expected trailing newline after POSIX TZ footer" unless stop < bytes.bytesize

      PosixRule.parse(bytes.byteslice(start + 1, stop - start - 1))
    end
  end
end
