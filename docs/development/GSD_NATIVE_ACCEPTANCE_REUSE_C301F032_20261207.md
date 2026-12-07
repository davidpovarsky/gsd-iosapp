# GSD native acceptance source qualification — 7 December 2026

Reporting conversation: `conv-c301f03200624144b2dfbfffdd80bc58`.
Native owner: built-in ChatGPT subagent `/root/gsd_native`.
Coordinator owns SDK integration, release and the shared mailbox.

## Status and evidence boundary

The historical cumulative 21 scenarios have been recovered from their original receipts.
All 13 retained receipt files were read on their original Mac hosts and every retained
`xcodebuild.log` SHA-256 was recomputed and matched its receipt. They represent exactly
21 unique test/family/language combinations. This is historical composite evidence,
not a fresh 21-pass invocation on the current product.

The older Hebrew iPad r5 invocation remains **failed (2 passed, 2 failed)**. Only its
successful widget and provider cases contribute to the historical map. The later r6
invocation supplies the repaired navigation and cloud cases. No failed run was relabeled.

Machine-readable paths, complete source/SDK IDs, receipt hashes, log hashes and the
21 variant keys are in `GSD_NATIVE_PRIOR21_RECEIPTS_20261207.json`.

## Original scenario map

| Scenario | Profiles | Historical source | Current qualification |
| --- | --- | --- | --- |
| Navigation, canonical editor, charts and RTL | iPhone/iPad × English/Hebrew (4) | dd00f9b; Hebrew iPad e9cb9af | Re-run. ContentView, navigation roots and launcher placement changed. |
| Localized widget view | iPhone/iPad × English/Hebrew (4) | dd00f9b | Retain unchanged view assertions. The --demo-home branch directly presents DemoHomeScreen before ContentView and never constructs GSDHanlinRootHost. |
| Hanlin providers, ChatGPT pre-consent and real tool workspace | iPhone/iPad × English/Hebrew (4) | dd00f9b | Re-run. Original SDK host, composer, sheet/inspector and real-result selectors changed. |
| Closed-app cloud round trip and local upload | Hebrew iPad (1) | e9cb9af | Re-run the UI-mediated flow. Cloud contracts are unchanged by this lane, but account/settings/navigation roots changed. |
| Mixed rich content, table/form values, save and reopen | iPhone/iPad × English/Hebrew (4) | iPads dd00f9b; iPhone English ad1ea4f; Hebrew 3940ebf | Preserve the successful original rendering/value round trips with the qualifications below. |
| Rich-content action on the canonical task | iPhone/iPad × English/Hebrew (4) | dd00f9b | Preserve the original action/TaskStore assertions with the qualifications below. |

### Why the 12 historical cases can be retained, and what they do not prove

The four widget cases exercise the separate DemoHomeScreen branch. App/GSDApp.swift,
App/Demo, widget rendering and GSDSnapshot inputs are unchanged; they do not enter the
new chat presentation host.

The eight rich-content cases use the actual editor, original Hanlin rich renderer and
canonical task actions. The SDK difference from the historical
`f94d954488fc541da238592d45ffdee00c8bd3ef` to
`fe9941064395ae87d0946dfcf1211b076981f896` is restricted to
`HanlinChatPresentation.swift`; rich renderer, native controls, agent/host contracts,
portable rich document implementation and TaskVisualizationKit input do not change.
TaskVisualizationKit remains `086ab8a11a446b5db8f0515c0a54a4fc77119fa8`.

The editor difference since dd00f9b adds title FocusState and releases that focus when
the iPhone-only Show All Details control expands the sheet. The iPad branch does not
execute that control. The later iPhone mixed receipts already exercise the corrected
editor at ad1ea4f/3940ebf. The content-action path uses the same saved canonical task
and original action callback; no new action implementation has been introduced.

Since Build 52, GSDJSON now creates fresh coder instances and emits sorted object keys.
The original payload fields and rich-content document values remain the same. The
Build 53 full GSDKit runs supply the later core validation; the historical native
receipts are not silently attributed to that new core source.

ContentView does wrap the ordinary rich editor's parent in the new Hanlin root host.
Therefore renderer equality alone is not a complete current-product qualification.
The retained eight traces prove the unchanged content/action assertions. Fresh
navigation/editor, launcher, inactive-host and sheet/inspector checks on the final
candidate must cover the changed global host/focus behavior before the coordinator
can describe a qualified composite acceptance. These traces do not assert that the
new host was present during the original runs.

## Exact newer receipt identities

| Artifact | Receipt SHA-256 | Log SHA-256 |
| --- | --- | --- |
| native-r6-ipad-he-base-final-r1 | e566e2d144398b8fbfb05e0346532ec9c43d810af03a8cbcceac3a38ad777348 | 9d9968a8b5748494ca276ccf15a3a7d1bc42489bbed07617eff0f2bd01f85ee9 |
| native-r7-iphone-en-mixed-final-r1 | 3aec08d4c5facb986bf1d94cb42832771a97c878be6b8c34e3a378306813a601 | 420df1f341c5fac222451221fb8ec3c7e6db64007a8de82067cdb1619f933e2e |
| native-r8-iphone-he-mixed-final-r1 | 49da5c70ab1148909e30c2f6a917e2c216a9084ee91d61700ec3d737c82cacfe | c2a39d1edaa7ff1dfca094585e6232552bda62332fcaa5e086de6b2ca9e7a902 |

The often quoted 420df1… and c2a39d… values are log hashes, not receipt hashes.

## Current failure investigation

At original source `e6b54327aee614d2f19d0376961ffdd1aa39bb63`, exported xcresult
accessibility evidence contains both real completed tools, the actual created task ID,
and the exact final assistant text “Hanlin native workspace ready.” rendered as the
original SDK native TextView. The previous StaticText query was stale. The strict
HTTP fixture, original engine, consent, both real tool results and canonical task
assertions remain intact.

The same evidence exposed a product issue: the original morphing composer action
panel stayed expanded after opening MCP settings and sending. The host now closes
the original expanded/page bindings, promotes a tool-requested workspace sheet to
the original controller's large detent, and sizes the card within the available
conversation area. No parallel UI or engine was added.

Source `90a86d1ec94ac12f71d9c2a880ac3d32c3560574`, SDK fe994106:

- Signed build-for-testing job `job_e15f938c08f4`: passed.
- iPhone Hebrew `job_73381f6df222`: failed before the chat at Matrix tab hittability.
  The recorded frame shows ordinary Matrix content and visible tabs; it does not
  show a model-settings overlay, so that failure is not attributed to such an overlay.
- iPad Hebrew `job_d629c8ce5edb`: one passed, one failed. All three original launcher
  modes and draft handoff passed. The provider test passed exact final tool text,
  panel collapse, keyboard release and real inline task/Expand coexistence, then
  failed a global first-match task query after full-screen expansion. The recording
  shows the actual expanded canonical task visible.
- The test now scopes the expanded workspace independently of the retained inline
  copy, requires exact canonical ID equality, and waits for the actual task to
  become hittable. Its expected task and all mutation assertions are unchanged.
- Optional post-test simctl diagnostics for the finished iPad suite were stopped
  after they blocked result finalization. Only the verified owned diagnose child
  received SIGTERM. The final xcresult and failed receipt were retained unchanged.

Original source receipts and recordings remain in the owned Mac1
`.native-validation/` directory. The current changes have no GSDKit, task-engine,
cloud-contract or original fixture source delta.

## Core evidence

`GSD_53_POST_RELEASE_COMPLETION_EVIDENCE_20261206.md` records the two complete
1,804/1,804 GSDKit runs. The current original-UI lane changes no executable GSDKit
source from the released b75fa30e base; the only GSDKit delta is whats-new.json.
Those earlier suites are retained at their recorded source. They are not reported
as new executions by this conversation.

## Open gate

The coordinator's canonical SDK lifecycle fix
`53492f1a3bdc837e8d507968326e5e803566cf4b` is installed and checked through the
original pinned installer using Python 3.12. Build and run the nine invalidated original scenarios and impacted launcher/
draft checks on the exact combined source. No current-source full acceptance or
release approval is claimed by this document.
