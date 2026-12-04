# GSD actual PocketBase capacity acceptance

04 December 2026, source `0f9797b6261fef88090855c0f4a2d8126f80bea4`. Owner: GSD-LORVEX-COMPLETION-PRO, `conv-ffe07ff435bd42b8822960d4fe2aed3c`.

## Result

PASS: 10,327 actual HTTP requests in35.673seconds through the original gateway and PocketBase0.40.6. The account grew through100,1,000,5,000 and10,000 tasks. Each stage read the complete paginated account, preserved Hebrew/English/combining characters, rejected foreign reads/writes and allowed exactly one of four competing guarded writes. All10,000 task records survived a cold restart of both owned services with exact field readback. Both fixture accounts and all tasks were then deleted; old sessions returned401 and SQLite integrity/foreign-key checks passed. No production endpoint was contacted.

The request deadline stayed15seconds. Native UI, true windows, physical devices and TestFlight remain separate acceptance gates. Existing30,028 portable checks and the24-hour46,080-group soak were not rerun or counted here.

## Measured latency

These are observations on a shared Google Cloud Linux host with synthetic data over private loopback. They are not iPad or production benchmarks. Each list group includes the large account pages and one sentinel-account page.

| Account tasks | Creation p95 ms | List page p95 ms | Four concurrent guarded writes, max ms |
|---:|---:|---:|---:|
| 100 | 25.504 | 17.263 | 9.587 |
| 1,000 | 16.112 | 19.294 | 7.173 |
| 5,000 | 15.269 | 18.364 | 7.022 |
| 10,000 | 14.581 | 46.747 | 7.537 |

Cold-reopen list-page p95 was22.775ms. Deleting the10,000-task fixture account took3.308seconds. This run demonstrates server capacity and persistence for these operations, not client-render performance.

## Reproduction and source binding

`cloud/qa/pocketbase_capacity.py` launches only its own local services and refuses root execution or a network namespace with external interfaces. Invoke as the ordinary fixture owner within a private loopback-only network namespace, with explicit source, sourceSHA, PocketBase binary, Node binary and a new output directory. The script never accepts an external origin. All21 JavaScript product/test inputs were rechecked against Git at the specified source, and against their pre/post-run hashes.

Evidence root: `/mnt/development/projects/evidence/gsd-pb-capacity-ffe07f-20261204`.

- Result SHA256: `69bce7d3ef7d3a629d756bc3e4dcab876cd0ac2ab798666487683fcc01cb3352`.
- Raw requests SHA256: `986a4acd524e7263517d9a0e5bddb8ee1aefd511b0aeb70ba156ee7e0221e354`.
- Harness SHA256: `9535472d16f36f967b88feb0e1ef723a072925257d3ac7ddaeed9911af89c2eb`.
- PocketBase SHA256: `8e9805c9d92c50a4ff2bce97579d13e2ddfa138cab10cf6f9e8f6db8016ffa30`.
- Node SHA256: `67ca5783febb8bf85736c79fcdd92c8d6d465a0eb2a082672bcdfa76a506751c`.

The per-stage records, raw request timings and terminal result are retained. Both service children and log-reader threads were reaped. The original source remained unchanged.
