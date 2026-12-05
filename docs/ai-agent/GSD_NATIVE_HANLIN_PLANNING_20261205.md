# Native Hanlin planning — 2026-12-05

## Product behavior

The original GSD Hanlin catalog exposes optional \`planned_at\` on \`create_task\` and \`update_task\`, with \`clear_planned\` on update. Omitting both preserves planning; explicit clear persists a known clear; setting and clearing together is refused before authorization or mutation. Planning remains independent of the due date, reminders, timer and focus fields.

The adapter calls the original TaskStore create/saveEdits paths and original SQLite/outbox. It preserves task identities and rich documents. Civil components are validated before the existing Foundation ISO parser; the original TaskExport representability guard is reused publicly rather than duplicated. Impossible dates, missing timezone, unsupported storage sentinels and ambiguous arguments refuse the entire write.

Tool output preserves the original millisecond planned date. Existing date fields retain their previous seconds-only ISO representation. This is an adapter/schema addition, not a second task engine.

## Exact source and execution

- Product commit: \`679c989\`, on original late RICH GSD \`7db64b86a9d871d659e49cbe1ee821d72dfa4cc4\` and original Hanlin \`f94d954488fc541da238592d45ffdee00c8bd3ef\`.
- Integrated native source \`8d5a63fc8b08a6825e5bc3847b1a75dfce617150\` also includes accepted Core \`d0f1a95\` and conditional Undo \`e62d96d\`.
- The first build failed before tests because the new test attempted to encode a non-Codable SyncQueueItem and nested two \`#require\` macros. Its original result/log/input map are retained.
- Fixture-only correction \`0a9ac8284cb932e03dffb984c7ee1c86bb12b71c\` compares the complete original Equatable queue values and extracts the required ID separately. No product code or assertion was weakened.
- Native Apple command: \`xcrun swift test --package-path Packages/GSDHanlinAgent --scratch-path <owned evidence>/native-hanlin-build --disable-automatic-resolution --skip-update --jobs 2 --filter GSDPlannedDateToolTests\`.
- Exact original package lock remained unchanged. Canonical SDK install/check passed with pinned installer SHA-256 \`a3d48015fe40ac67c3e375fbfdf0404cd77c83ae17fdb6e01f975d5c868b4463\`. The late original commit was recovered through existing pinned SSH from the canonical Hanlin Git mirror because the unauthenticated bootstrap URL returned404; no fork or version substitution was introduced.

## Actual acceptance

At 22:00:10 UTC, 10 test functions passed, including one with16 parameter cases: **25 cases**, zero failures. Test runtime4.894s; total command19.690s. All423 selected original GSDKit/adapter/lock inputs remained identical before and after.

The cases cover schema discovery; original create/get/list identity; .125/.375 output precision; independent due date and rich content; update and omission; explicit clear; sixteen invalid date forms; conflicting or wrong-typed arguments; valid leap date and .001 sentinel neighbor; declined consent; same-ID replay; and Trash/outbox preservation.

- Candidate raw log SHA-256: \`54fc6ec4fae1c087dad2ae0789609820e736f64d62bc9d686323cc4c6354e6c0\`.
- Preserved initial compilation failure log: \`3c05a296fd33330a015260ba67effbba14256e169d650ea8f7ff0b7d3a4336cf\`.
- Controller results, full logs and input hashes: \`/Users/m1/builds/gsd-next-cloud-evidence-a81ecac4/native-planning-r1-*\` and \`native-planning-r2-*\`.

This native adapter result complements the separately source-bound cloud MCP9 distinct cases plus installed-layout1, original Core planning149 and Wire50 evidence. It does not represent a fresh whole-app21/UI/release run, nor an actual production deployment.

## Delivery and remaining product work

Published branch: \`fix/gsd-next-cloud-a81ecac4\`. The UI owner consumes the same original planning field and committed mutation receipt for direct editing and Undo. Actual Calendar/RICH behavior, current full native application acceptance and TestFlight52 remain separate open gates.

A read-only App Store Connect refresh at21:47:52 UTC confirmed GSD4.1.0(51) and Lorvex1.0.0(172) remain VALID/IN_BETA_TESTING;52/173 were absent.
