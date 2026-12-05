# Planned date: PocketBase empty sentinel — 2026-12-05

Owner: agent-ba82755d15094045b6ed9346a7f1cb52. Conversation: conv-a81ecac4a0fd467489df337f56ebd9e5.
Parent source: 262ced1452440e5f345b15c9e0521df633ca9e6f.

## Product change

The original TaskExport.isRepresentablePlannedDate boundary now refuses a planned date when its original ISO output is exactly 0001-01-01T00:00:00.000Z, or when its original milliseconds JSON representation reaches the PocketBase/Go zero instant, -62135596800000. The numeric check also covers the existing millisecond storage normalization. Fractional values that normalize into the empty sentinel cannot enter the live task/outbox.

Foundation's existing ISO8601DateFormatter uses historical calendar behavior near year one: the Go-zero absolute epoch formats as 0001-01-03 on this Apple toolchain. The wire ISO and numeric library representations therefore require separate checks. Neither formatter, parser, JSON date strategy, precision tolerance, date ordering, nor planning horizon changed. Dates one millisecond to either side of the numeric sentinel and the ISO .001 neighbor retain the original behavior. The original formatter already cannot round-trip year-zero input; this change introduces no additional year-range policy.

Existing TaskValidator, the represented planned_date Wire decoder, and original CloudLibraryRepository payload repair share this boundary. The model/wire/store tests use actual existing serializers. Create/save refusal retains all live/recovery/outbox rows and emits no mutation callback.

## Native evidence

Host: authenticated Scaleway Mac2, Apple Swift 6.4 (swiftlang-6.4.0.34.1), arm64, macOS27.
Workspace: /Users/m1/builds/gsd-next-core-a81ecac4.
Evidence: /Users/m1/builds/gsd-next-core-a81ecac4-evidence.

- Initial new-fixture compilation failure retained as sentinel-red.log; missing fixture constructor timestamps were corrected before behavior runs.
- sentinel-red-compiled: 15 cases, 9 expected failures and 6 neighbor passes on unchanged product. Log SHA256 d784c58c545b7e13a82e1f432f9457debb9fa06f59abe0a4de317830fdaf99df.
- sentinel-numeric-red: 9 selected cases, 7 expected failures and 2 neighbor passes on unchanged product. Log SHA256 d8d4642588d7fa8cc7d71a50b862e26b90313b74665e0cbd5773ef0705b31d21.
- sentinel-green: 9 test functions, 24 cases PASS (22 new cases plus the two directly affected existing valid/invalid validator checks). Finished 2026-12-05T21:25:20.308855Z, exit0, unchanged source manifest, child reaped, no remaining process-group members. Log SHA256 cd33844abf2e5b0c29c8b9634046e7d64f193a1f4e19147a40e40106fcd37ed0.

Command selection: swift test --filter 'PlannedDateSentinel|TaskPlannedDateTests/(validPlanningInstants|invalidPlanningInstants)', using owned scratch/cache and the pinned original package resolution.

The accepted late preservation coverage remains 147 prior passes plus 2 targeted passes; the separate Wire50 evidence remains retained. No full149/52, UI, 24-hour, signing, or release gate was repeated or claimed by this change. Root's server counterpart is 88c37fc with evidence head865d141; integration owns composed app/server acceptance.
