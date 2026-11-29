# Original Hanlin documents in task content

Date:2026-11-29. Status:Accepted under the owner’s implementation request.

The user needs rich task and reminder bodies, beyond the existing collection visualizations. GSDModel must remain independent from rendering frameworks, and existing descriptions/backups/sync clients must remain usable.

Store the original SDK’s versioned document JSON as optional opaque richContent on Task. Keep description as a short readable fallback. The SDK remains the sole parser, renderer, editor, catalog and state model. The host adapter creates stable identity and validates action authority against the current canonical task. SQLite and backup retain the raw document, including unsupported versions, without decoding it.

The local migration adds a nullable text column to active/archive/trash tables without a backfill. Wire rich_content absent preserves unknown content, empty clears, and a nonempty string is the SDK JSON. Push obtains content plus fallback from the current row, and editor merge changes them as a pair. Notification text uses description; its validated tap opens the same task content.

This preserves offline use, previous notes and original SDK updates without introducing a second renderer or task database. A copied/recurring task receives an independently persisted SDK state identity when presented. Unsupported documents keep their raw bytes and show fallback text; explicit replacement uses the current SDK.
