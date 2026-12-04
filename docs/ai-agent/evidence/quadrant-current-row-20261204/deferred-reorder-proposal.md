# Deferred Store.moveSubtask proposal

This is an unimplemented proposal, not accepted product behavior. Root prioritized shipped quadrant movement instead.

The 07:02 UTC tracked-source audit found no shipped caller of Store.moveSubtask. Only two original TaskStoreDepthTests call it. TaskEditor uses its own local Array.move and later saveEdits; EditorMerge explicitly merges the subtasks field as a whole. Changing the unused Store API would not prove a fix to that editor path.

For a future approved scope, a stable-ID design could validate caller offsets before indexing, capture selected IDs and original neighbors, then operate only on transaction-current child values. Non-selected current siblings would retain their relative order; deleted selected children/parents would not return. Same-snapshot front/end/straddling output must stay exact.

A proposed policy was absolute current front/end boundaries and interior insertion before the first surviving original right-side anchor, otherwise after the nearest surviving left-side anchor. If neither anchor survived while unrelated new children remained, or duplicate IDs made selection ambiguous, an explicit typed failure would be preferable to guessing. Empty/effectively unchanged/all-deleted selections could become no-op. Invalid offsets currently trap, and empty moves currently stamp/queue; these changes need explicit policy approval because existing documentation specifies no stale/invalid-input behavior.

No moveSubtask, editor, host, model merge, or UI source was edited.
