# Approved implementation addendum

The original design remains frozen at SHA256 391b7a805080027b142aa7a56b0707bedb9a2786078d6b2e082ec39f3b6de637.

Root and the independent reviewer inspected the existing `TaskStore.canonicalTags` implementation and approved one additional declaration change: mark that existing static function `nonisolated`. Its body uses only the supplied strings and a local Set; its exact body is preserved. This lets the original normalizer run in the existing repository's Sendable transaction transform. No duplicate normalizer, actor state access, general `save` change, repository change, or new concurrency API is introduced.

The candidate changes only `TaskStore.saveEdits` and that one declaration. Default-reminder settings are captured once after admission to the existing queued-mutation FIFO. Each retried transaction rereads the current task and existing per-task generation records. The original EditorMerge, Saved refusal, canonical tags, nil-default normalization, full validation, and separate domain/queue clock reads retain their documented order. Notifications and mutation callbacks occur only after the repository returns its normalized committed task.

Before product editing, the original source produced 19 failing atomic-contract cases and 9 passing cases, plus one fixture failure caused by the unsupported default-reminder value 45. The original allowed list is [15, 30, 60, 120, 1440]. Only that fixture assignment and matching expectation were corrected to 60; its isolated original-source control then passed. The full original RED and the compile-only Swift immutable-capture correction are preserved separately.
