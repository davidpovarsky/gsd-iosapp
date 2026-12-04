# Actual PocketBase capacity acceptance

Authorized scope: GSD-LORVEX-COMPLETION-PRO, conversation conv-ffe07ff435bd42b8822960d4fe2aed3c.

The existing 30,028 portable checks used a synthetic backend. The accepted24-hour actual PocketBase run used16 tasks per account. This check fills the large-account real-database gap without repeating either campaign.

Use the original0f9797b6261fef88090855c0f4a2d8126f80bea4 cloud source, existing PocketBase0.40.6 and Node binaries, two synthetic accounts, ordinary user and a private loopback-only network namespace. Grow100/1,000/5,000/10,000 tasks through original HTTP endpoints, read all pages, compare original Unicode fields, issue four concurrent guarded writes with one winner, reject cross-account reads/writes, restart both owned services, verify all persisted rows and SQLite integrity, then remove only synthetic accounts and verify session refusal. Capture per-request durations/bytes and exact hashes. Original15-second request deadline stays unchanged. Shared-host measurements are observations rather than device benchmarks.

No product source or authorization policy changes, no production traffic, no Apple build or existing suite replay. Preserve failed attempts and source identity. Final receipt must include real terminal status and all owned process cleanup.
