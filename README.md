# SpinZone (`spin-zone`)

Time zones for CRuby and native Spinel programs using system TZif zoneinfo files and POSIX TZ footer rules — a zero-dependency replacement for `tzinfo`.

## Installation

Add to your `Gemfile`:

```ruby
gem "spin-zone"
```

Needs system `tzdata` (`/usr/share/zoneinfo`, or `TZDIR` / `dir:`). Minimal containers without `tzdata` raise `SpinZone::MissingTzdata` with a clear message.

## Usage

```ruby
require "spin_zone"

zone = SpinZone.get("America/Chicago") # reads the file: keep the zone, threads can share it

# UTC -> local Time (same instant, zone's UTC offset applied)
local = zone.utc_to_local(Time.utc(2026, 7, 15, 12, 0, 0))
local.strftime("%Y-%m-%d %H:%M %z") # => "2026-07-15 07:00 -0500"
zone.abbreviation(local)            # => "CDT"
zone.dst?(local)                    # => true

# Local wall time -> UTC Time
zone.local_to_utc(2026, 1, 15, 6, 30, 0) # => 2026-01-15 12:30:00 UTC

# Ambiguous fall-back time (occurs twice)
zone.local_to_utc(2026, 11, 1, 1, 30, 0, dst: true)         # => 2026-11-01 06:30:00 UTC
zone.local_to_utc(2026, 11, 1, 1, 30, 0, dst: false)        # => 2026-11-01 07:30:00 UTC
zone.local_to_utc(2026, 11, 1, 1, 30, 0, ambiguous: :first) # => 2026-11-01 06:30:00 UTC

# Nonexistent spring-forward gap time
zone.local_to_utc(2026, 3, 8, 2, 30, 0, nonexistent: :next)  # => 2026-03-08 08:00:00 UTC
zone.local_to_utc(2026, 3, 8, 2, 30, 0, nonexistent: :shift) # => 2026-03-08 08:30:00 UTC

# Local calendar day bounds in UTC (handles 23h, 24h, 25h, and midnight-DST days)
start_utc, next_day_utc = zone.day_range(2026, 3, 8) # half-open [start, next_day) for SQL
zone.day_start(2026, 3, 8)                           # => 2026-03-08 06:00:00 UTC
zone.day_end(2026, 3, 8)                             # => 2026-03-09 04:59:59 UTC
```

## Guarantees & Safety

- **TZif v1/v2/v3/v4 + POSIX TZ footer:** Reads 64-bit transition tables and evaluates RFC 8536 POSIX TZ footers (`Mm.w.d`, `Jn`, `n`, signed `/time` including negative and `>= 24:00` hours, northern and southern hemisphere DST) for dates through 2100 and beyond.
- **Safe zone names:** Rejects path traversal (`..`), leading/trailing slashes, backslashes, NUL bytes, metadata files (`zone.tab`, `posixrules`), and symlinks escaping the zoneinfo root (`SpinZone::InvalidZoneName`).
- **Explicit ambiguity and gap errors:** `local_to_utc` raises `SpinZone::AmbiguousTime` or `SpinZone::NonexistentTime` by default unless `dst:`, `ambiguous:`, or `nonexistent:` is specified.
- **Leap seconds:** the `right/` files count them and `Time` does not, so they raise `SpinZone::InvalidTzfile`.
- **Zero runtime dependencies:** Pure Ruby with hand-written RBS signatures in `sig/spin_zone.rbs`.

## Verification

```sh
./bin/lint
./bin/strict
./bin/verify --index
./bin/check_tz
```

`bin/check_tz` compares every system IANA zone with CRuby's own `TZ` handling from 1970 to 2037 and with Python's `zoneinfo` from 1900 to 2100, then CRuby with Spinel `2026.12.22.1`.

## License

MIT
