"""Compares integration/zoneinfo_dump.rb's lines on stdin with Python's zoneinfo."""
import sys
import zoneinfo
from datetime import datetime, timezone

zoneinfo.reset_tzpath(to=[sys.argv[1]])
count = 0
wrong = 0
for line in sys.stdin:
    kind, name, at, one, two = line.rstrip("\n").split("|")
    zone = zoneinfo.ZoneInfo(name)
    if kind == "u":
        local = datetime.fromtimestamp(int(at), timezone.utc).astimezone(zone)
        want = (str(int(local.utcoffset().total_seconds())), local.tzname())
    else:
        wall = datetime.fromisoformat(at)
        # fold 0 reads a time that doesn't exist with the offset from before the change
        want = tuple(str(int(wall.replace(tzinfo=zone, fold=fold).timestamp())) for fold in (0, 1))
        if kind == "g":
            want = (want[0], two)
    count += 1
    if want != (one, two):
        wrong += 1
        if wrong <= 20:
            print(f"MISMATCH {line.strip()} zoneinfo={want}")
print(f"{'FAIL' if wrong or not count else 'PASS'} zoneinfo: {count} answers, {wrong} differ")
sys.exit(1 if wrong or not count else 0)
