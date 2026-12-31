# Changelog

All notable changes to this project will be documented in this file.

## 0.1.1

- Fixes a broken link in the API reference. The code did not change.

## 0.1.0

- Initial `spin-zone` (`SpinZone`) implementation: TZif v1/v2/v3/v4 reader, RFC 8536 POSIX TZ footer evaluator, safe zone-name validation and symlink containment, `utc_to_local`, `local_to_utc` (with explicit ambiguous/nonexistent policies), `day_start` / `day_end` / `day_range`, RBS signatures, and checks of every system IANA zone against CRuby and Python's `zoneinfo` (1900–2100).
