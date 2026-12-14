# GSD explicitly authored MCP tags — 14 December 2026

Base: 6e63b7496e21998ab306ee71a3aed7ef00116c15.
Owner: Shachar, agent-fb2913a81c954098be12b1ee0a4ca275.
Branch: fix/gsd-mcp-tag-write-parity-shachar-c82b4f9b.

After completing and verifying PR10, source review found the same native-contract gap in create_task and update_task with explicit tags. TaskStore.create at 419–427 and save at 470–478 both call canonicalTags before validation; the gateway currently copies authored tags unchanged.

The next bounded repair will reuse the already qualified canonical algorithm through one task-domain helper for all three explicit tag writers. Do not normalize tags omitted from an update, read/sync-pulled data, or unrelated fields. Preserve the input schema (at most 20 entries before conversion), empty/omitted defaults, explicit clear, account scoping, full-row/rich-content integrity, versioned CAS and request receipts.

The twelve additional HTTP cases and the shared-helper repair are complete. Yuval reviewed the entire delta and original authority: CLEAR. Next: normal merge and exact post-merge verification. No production or native release action.


## Actual results

- RED at 19:57:09–19:57:14 UTC, unchanged product6e63: 45 tests, 37 passed and 8 failed, zero skip/cancel. The eight failures are the four original native oracle cases in each of create_task and update_task. RED log SHA256 3f02a12929d6dd1376da98c853ceb95aede9c9e5a8142f1c67b7934f362f1c2b.
- Candidate five-file regression at 19:58:30–19:58:44 UTC: 91/91, zero skip/cancel. This includes all45 tag cases; it is not91 new tests. Log SHA256 836930306e42831f386bdf11a47fb4e98277cd188557e9e1253047f9139e9f5a.
- Node v24.22.0. The raw receipts preserve the command, before/after source hashes and actual process result. Observed peak455136KiB. The actual gateway and OAuth handler run only with local synthetic storage/accounts.
- Native oracle13 from PR10 is reused because the canonical algorithm is unchanged. No second Swift execution or app acceptance is claimed.
- Input schema, malformed stored bulk-array refusal, CAS/version and receipt behavior are unchanged. The original bulk tests all still pass after extraction.
- A successful explicit update does not change other stored fields, including rich content bytes. An unrelated update with tags omitted does not normalize legacy spellings.
- The original pre-fix source of all45 tests is preserved as a text artifact outside test discovery. Raw TAP is losslessly compressed; no log trimming or whitespace gate override.

Candidate product hashes:
server.mjs: 1cbc060ae96723d718110e7b711ff09bc4b0556d036edf0368785a98afbd3e2f
task-domain.mjs: 6d497853a2eb8e9461253bc5dcc17919d07f9c1073f389a8cc89b0cba7f28f52
bulk-tag-limit.test.mjs: 2e5d9adda5fd6da60fcffc03dd009ddeaddd7c52b9df6f87f9a2244a40596fe0
