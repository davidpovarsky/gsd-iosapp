# Original Calendar native acceptance — 2026-12-05

## Qualified product and scope

The original full Calendar persistence method passed on iPhone 17 Pro / iOS 27.0 (24A434), English, using ordinary UI-created on-disk tasks. This is one actual Calendar profile; it does not claim full GSD21/Lorvex28, iPad/RTL, planned-date/Undo, or TestFlight acceptance.

- App: `016b833d81ce9192e4d262745cadfb19d2a3c430`
- Original TaskVisualizationKit: `adaf2796c40172f37f2dbf789562e29f7192c4df`
- Original Hanlin SDK: `d65bb9a3c69bd78b0ed4da7279029019ea66726a`
- Unchanged original XCTest file SHA256: `19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f`
- Frozen Products manifest: `1bdb07e358091087956da41407867d7b1e12c985afbbb2fb08b7d7ad68791cc9`

## Actual correction

The original native date switch received its physical input through a Form cell but did not toggle. Its shared date editor now uses the original Toggle/DatePicker/state/Save/Cancel in a scrollable stack, with complete padded native touch bounds. The actual native switch now changes 0→1 and Save writes the original SQLite task and outbox.

The completion button remained a unique enabled 44×44 control inside the inspector, yet isHittable was false. Native geometry showed the Calendar ScrollView still spanning the inspector and its December27 day cell covering the button center. The inspector is now a normal layout sibling of the scroll content, preserving all original task IDs and callbacks. The same unchanged strict completion method then passed, including real completion and outbox publication. No compiled input probe remains in the product.

## Full original persistence flow

`GSDCalendarPersistenceUITests/testCalendarLiveTaskActionsAndPreferencesSurviveColdRelaunch` passed 1/1 with zero failures, skips or expected failures. XCTest duration 271.393s; xcode execution 284.703s; controller terminal 2026-12-05T23:21:54.399085Z. All nine original checks passed, including cancellation without writes, saved due-date clear, completion, month/week/day navigation, cold relaunch, preference retention and reopening the original canonical editor/table.

The unchanged original SQLite reader observed six checkpoints with zero SQL writes. Seeded and cancelled snapshots are identical. Completed, presentation and reopened snapshots are identical. Date-clear and completion transitions validate only their original allowed fields, actual outbox envelopes, unchanged IDs, unrelated tasks, schema, archive and trash. All 1,611 source inputs, SDK state and frozen Products were unchanged before/after. The fresh device 808C8293-52B8-4E24-BD66-D177BD740D9C is retained and shut down.

- ResultSHA256: `9b13d52dc7bc3fc835c01733a7630e69e3eaf5f6d34dd9f886374eb131ce47be`
- Raw native logSHA256: `e3af3317be3291ec95a8e2a193d6a7916cfe4330fcd4e1b60e1265d4d80e0719`
- UI observationSHA256: `84d61b8c68f800ad77b9124455380e48de9e484b493c35e527becdaa71ca3d4b`
- Original full observerSHA256: `65da16f39db72559cbc403f482060e03ec7d32e5fa42ce64908d1744ca0d9dc4`

Full evidence remains in `/Users/m1/builds/gsd-calendar-next-a81ecac4/full-calendar-phone-en-v1`. The adjacent JSON is a portable summary, not a replacement for raw screenshots, accessibility captures, logical snapshots and xcresult. All original failed runs remain separate.

## Reproduction and next gates

The preserved execution controller is `scripts/calendar_full_native_acceptance.py`; its original executed file hash is recorded above/in JSON. It binds the exact App016 source, frozen Products and original external full checkpoint observer. Run it only with a fresh evidence destination and the exact original inputs, or create a separately recorded successor controller for another source/profile. Never relabel existing Products to a new source.

The separate Calendar processing candidate `9538ffef2b309ee35298420373f339494c5de34b` (parent513dace) is not included in this accepted product. Its native 13-function gate and seven paired 10,000-task projection timings are still pending. It changes no task engine or persistent task cache. The preserved pending controller is `scripts/calendar_projection_native_acceptance.py`.

Integrated App d545/SDKf94 candidate 52, iPad Hebrew release 4 and original rich-content cases, Graph477 assistive zoom, expanded planning/Undo and actual multiwindow behavior remain separate gates.
