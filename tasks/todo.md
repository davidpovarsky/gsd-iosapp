## Original Hanlin native tool acceptance (2026-12-07)

Standard tier: host presentation bindings, native accessibility queries and coordinated canonical SDK pin; task engine, provider fixture, schemas and persistence remain unchanged. Authorized continuation GSD-LORVEX-FINAL-CONTINUOUS-COMPLETION-PRO, conversation conv-c301f03200624144b2dfbfffdd80bc58, owner root/gsd_native.

### Resuming From Here

- Recorded e6b54327 Hebrew iPhone failure is a stale StaticText query: the xcresult hierarchy contains the exact final provider response as the original Markdown TextView, both completed tool labels, and the real created task ID h6kn9Eo_493NSM1OYKbqk. Do not relax the two-tool provider contract or manufacture results.
- Real host defect: selecting MCP leaves HanlinMorphComposer expanded, with only 85.5 points for the transcript in the medium sheet. Its fixed 580-point workspace cannot keep the task and Expand usable together.
- Plan: query the original TextView with the exact final response; assert the action panel closes after MCP and send; collapse the original composer bindings on selections/send; enlarge the original SDK sheet only for an actual tool-requested workspace and size that workspace to available transcript space.
- Verification: exact signed simulator build; the full original provider/tool/consent/card/editor test on Hebrew iPhone and iPad, plus impacted launcher/draft/presentation test. Reuse prior unchanged core and cloud evidence. Build/test receipts remain in .native-validation; release/integration belongs to root.
- State:90a86d1 signed build passed. iPhone HE failed Matrix tab hittability; video shows ordinary Matrix content, not a settings overlay. iPad HE launcher/draft passed; provider test reached both real results, usable inline task/Expand and keyboard dismissal, then failed a global lookup after full-screen expansion. The follow-up scopes the actual expanded workspace, preserves the exact canonical ID, waits for hittability and removes the card height floor.
- Coordinated original SDK lifecycle fix53492f1 installed through the original installer and --check using existing Python3.12.16. The initial system Python3.9 import failure is retained; no helper was bypassed. Root owns canonical SDK changes.
- Historical21 uniquely mapped across13 original receipts; all log hashes verified. Preserve12 qualified widget/rich traces with the explicit source/path boundaries in docs/development/GSD_NATIVE_ACCEPTANCE_REUSE_C301F032_20261207.md. Re-run9 original host/navigation/cloud cases and impacted launcher checks on the combined candidate. No current21 pass is claimed.

## Rich content backfill (2026-11-29)

### Resuming From Here

- Final core green: 203/203 methods passed, no skips; original guarded-write/session/account/reminder assertions retained.
- Initial red (7 failures), movement red (5 failures) and R15 red (1 failure) are retained with the final evidence. The expanded 195/203 candidate is retained too; only its mock detail route needed correction.
- Exact composite GSDKit manifest: cc1f0a4e203aa3359b9496979fd704a5056425bf5c47794496dd63fd0b8b92ae, all 345 files checked against canonical backfill plus the approved auth pair.
- Done: backfill 19aaa91f, ordered auth 59ce036a / 539fba96, then cloud 6afabc4c / 81039c2c. All 345 final core files match the green manifest; auth bytes and the entire cloud tree match their independently approved source. Prior app binaries remain historical.
- Auth renewal has its independent 46/46 passing proof. Cloud fixes have 37/37 unit tests and 9 actual isolated HTTP groups passing.
- The original SDK typing-race fix is now pinned at f8bb9565b45a5b26327b0c02b9c88d393caf20ee. Canonical install/check and portable provenance passed; original notice/legal/runtime assets match Git bytes. Await coordinated native admission for the final five-target iOS build, Catalyst compile and 21 UI executions. Production activation and signed release gates remain.
- Spec and evidence: [rich content backfill](../docs/2026-11-29-rich-content-backfill.md).

## GSD Hanlin MCP build repair (2026-11-23)

### Resuming From Here

- Scope: finish the requested GSD iPad + Hanlin + ChatGPT MCP delivery. Lorvex remains outside this repair.
- All implementation changes are in code revision 383ff4833d0ae412d4cf37475ec70813d1cb28dc.
- Current native acceptance: https://github.com/davidpovarsky/gsd-iosapp/actions/runs/45111695893 . It was dispatched on that revision and is awaiting a GitHub Xcode runner. Do not create duplicate native runs.
- Previous queued run45106355079 at aaf31d5 was cancelled before any step ran, after almost an hour without a runner, when the consolidated current-code run was created.
- Earlier native45101502774 proved the device/IPA build and universal simulator build, seven SDK tests, three packaging tests and normal iPhone launch. Only old iPad simulator boot timed out before app installation.
- Simulator selection now uses compatible modern devices; one recovery is allowed only before app installation. Both device families must pass. IPA and simulator binaries are preserved before smoke tests.
- Public acceptance45110816923 passed all12 OAuth/MCP checkpoints on383ff, including a240069-byte Hebrew result;3 local/server regression tests passed including the exact1MiB UTF-8 boundary.
- Oracle is running serverSHA256 3f11aa7a1df46d205f129ea03fc78e52f89fd2a62fca24418de751a524888ac6. Its result limit now matches native1MiB; ordinary body limits remain128KiB. The exact public-test fixture was removed, both services are healthy and Lorvex's paired device remains.
- Next: complete current native run, inspect both screenshots, download and validate IPA archives, publish prerelease and finish Asana delivery tasks. Validator is prepared on Windows for run45111695893 and requires actual terminal-success metadata.
- Physical iPad signing/installation and personal ChatGPT OAuth pairing remain user-device acceptance; keep that Asana task open until observed.

# Release: GSD 4.1.0 (51) to App Store Connect (2026-12-20)

Branch `chore/release-4.1.0-build-50`, off `main` at `de8db7e`. The owner asked for a build and an upload to the iOS and Mac App Stores. Standard tier: the build number through `scripts/bump-version.sh set 4.1.0 50`, then the two `release.sh` runs.

- [x] App Store Connect already holds 4.1.0 builds 48 (iOS) and 49 (Mac). The owner uploaded them on Nov. 27 from a bump that was never committed. Build 47 from #126 is lower than both, so the release is build 50 on both platforms. No 4.1.0 store version exists yet, and 4.0.0 (44) is live on both.
- [x] The owner's `git pull` left a half-applied autostash, with 47 against 49 in `project.yml` and `project.pbxproj`. Both files went back to the commit, and the bump is `22ec423`. The owner's other stashed edits, `whatsnew.txt` and three schemes, are uncommitted in the tree again, byte for byte. `stash@{0}` still holds the original.
- [x] `cd GSDKit && swift test` passes 1,430 tests.
- [x] Release builds with signing off succeed for iOS devices and Mac Catalyst, with no errors. Both apps report 4.1.0 (50). The iOS app embeds the widgets, the share extension, and the watch app. Logs: `build/verify-4.1.0-50-ios.log` and `build/verify-4.1.0-50-mac.log`.
- [x] iOS upload. The owner ran it from a terminal with keychain access, because a Rex pane can't code-sign (`tasks/lessons.md`). The command was typed `--nobump`, which `release.sh` ignores, so the script bumped the build to 51 and uploaded 4.1.0 (51).
- [x] Mac upload: `scripts/release.sh --mac --no-bump`, after the iOS run. It reused 51.
- [x] App Store Connect shows 4.1.0 (51) as VALID on iOS and on the Mac. Build 50 never uploaded. No source file differed from the branch head at build time, and `528f480` records build 51.

## Resuming From Here

- **Done:** both uploads. App Store Connect holds 4.1.0 (51), VALID, on iOS and the Mac. The branch records build 51 in `528f480`.
- **Next (owner):** review and merge #127, and tag `v4.1.0` on the merged `main`. In App Store Connect, create the 4.1.0 version, attach build 51, paste the What's New text, and submit.
- **Blocked:** nothing. Code signing from a Rex pane still fails with `errSecInternalComponent`, so the next release needs the same handoff.
- **Open:** no simulator ran the app, because this Mac has no iOS simulator runtime installed, only watchOS 27.0. `whatsnew.txt` still holds the 4.0 store text. The store never got 4.0.1, so the 4.1.0 store copy should cover its iPad column fix too. The newest tag on the remote is `v3.9.0`: `v4.0` exists only in this clone, and `v4.0.1` doesn't exist.
- **Changed from the plan:** the Nov. 27 archive and export are renamed to `build/GSD-4.1.0-49-mac.xcarchive` and `build/export-4.1.0-49-mac`, so the release script's cleanup deleted nothing. The build is 51, where the plan said 50.
- **Assumption:** the marketing version stays 4.1.0, because the in-app What's New notes name it. Builds 48 and 49 never ship. `release.sh` skips a flag it doesn't know, and a one-line check would make it stop on a typo.

# Release prep: GSD 4.1.0 (47) (2026-12-20)

Branch `chore/release-4.1.0`, off `main` at `a448af9`. Standard tier: the version through `scripts/bump-version.sh set 4.1.0 47`, and the What's New copy. The web side is `chore/release-15.4.0` in `gsd-taskmanager`.

- [x] `project.yml` and the regenerated `project.pbxproj` say 4.1.0 (47). It's a minor bump: the quadrant header band (#108) is a visible change.
- [x] xcodegen 2.49.1 also moved `LastUpgradeCheck` to 1600 and rewrote three schemes. `project.yml` caused none of that, so those changes are discarded, per `tasks/lessons.md`.
- [x] `whats-new.json` is a byte-identical copy of the web authority. It adds Apple 4.1.0, Android 1.0.1, and web 15.4.0, and it catches up the Android 1.0.0 notes this copy was missing.
- [x] `cd GSDKit && swift test` passes.
- [ ] iPhone, iPad, and Mac Catalyst builds. Not run in the session, whose Xcode connection was stale. The owner runs them with `xcodebuild`.

## Resuming From Here

- **Done:** the bump and the notes, open as #126.
- **Next:** the owner's review. Merge the account hold first, #125, because the notes name it. It replaces #124, which closed unmerged when #123's branch was deleted. Then build all three targets and archive.
- **Blocked:** nothing. The app builds are the owner's to run.
- **Assumption:** the account hold ships in 4.1.0. If it stays out, its line comes out of the notes in all three repos.

# Native sync ports: confirm before absence, guarded task writes (2026-11-19)

Two phases, stacked. Phase A is `fix/confirm-before-absence` (`3b67bb5`). Phase B is `fix/guarded-task-writes`, on top of it, from `269910f` through the final fix wave. Spec and plan: `plans/2026-11-19-native-sync-ports.md` in the workspace root. The Android and web halves have their own worktrees. Real-server results for Phase A (both clients, failure on main and pass on the Phase A commits): `plans/2026-11-19-native-sync-ports-real-server.md`.

## Resuming From Here

- **Done:** the push confirms the account once per push before it acts on a task missing from the listing, and re-checks the session after that call. Updates and deletes of listed records go through `/api/gsd/tasks/{id}` with `expected_version` set to the listing's raw string. A 412 stays queued and uncharged, and the push moves on. A listed delete with no usable version is charged and not sent. Commits: `3b67bb5` (A), `269910f`, `625d26e`, `23d0ee1` (B), then `090cfbe`, `1cf5fb3`, `044f74e` and the docs commit (final fix wave).
- **Next (owner):** review both branches, decide the questions below, merge.
- **Blocked:** nothing.
- **Follow-ups for the owner:**
  - An equal-stamp push leaves the device 1 ms behind the server until the next pull, so an archive in that window never reaches the server (D5; decision pending).
  - Erase Everywhere under a refused token reads the guest's empty listing as "nothing to erase" and reports success while the server keeps every task.
  - A 401 from the push's identity check keeps the token, so there is no sign-in prompt.
  - A 403 on a single write ends every push.

# Matrix color pass: header bands and neutral tags (2026-11-16)

Branch `feat/matrix-header-band`, on `main` after the 4.0.1 release (#107) merged. Open as PR #108. Standard tier: seven view files and docs. No model, persistence, sync, or wire change. Record: `docs/2026-11-16-matrix-header-band.md`.

The owner ran `/impeccable colorize` with no target. The audit found the palette sound and its placement off. From three options rendered in the simulator, the owner chose the header band with neutral tags, plus two small fixes.

## Plan

1. Audit the tokens, the web contract, the July critique, and current screens in both themes.
2. Check contrast for each candidate pairing.
3. Render the options from one throwaway build and ask the owner.
4. iPad and Mac pane: the heading on a band in the quadrant's tint.
5. iPhone: the heading moves into the card as a band row.
6. Tag chips neutral on cards, in the editor, and in the onboarding sample.
7. Tide on the two gray prompts, and "Due today" in ink.
8. `swift test`, the iOS and Mac Catalyst builds, renders on iPad and iPhone in both themes, UI tests.
9. The record in `docs/`, the contrast notes, and this file.

## Resuming From Here

- **Done:** all nine steps, in PR #108. `swift test` passes 1,220 tests. The iOS simulator and Mac Catalyst builds succeed. The iPad Air 13-inch and iPhone 17 Pro simulators (iOS 26.5) render the band, the neutral chips, the tide prompts, and the ink "Due today" correctly in light and dark. The capture walk passes all 14 screens on iPhone. On iPad, `EscalationFlowTests`, `SavedFlowTests`, and `EditorSaveShortcutTests` pass. One Saved test failed in the class run and passed twice alone, which matches the known launch flake.
- **Next (owner):** look at it on a real iPhone, an iPad, and the Mac. Answer the open question. Review and merge #108.
- **Blocked:** nothing.
- **Open question:** the Delegate heading is ochre on its band at 4.17:1 in light. It passes AA as large text and no longer clears AAA-large. The web uses a darker ochre, `#74591C`, for this pairing. Should the band's title take it? The default applied is the raw ochre, because the owner declined darker ochre headings in August.
- **Open:** seven UI tests fail on the new iPhone 17 Pro simulator, on the unchanged code too, and the cause isn't diagnosed. One editor test is flaky there. Not rendered: the onboarding sample chip, the iPhone matrix in Edit mode, Mac Catalyst on screen, and anything on iOS 27, whose runtime was unavailable on this Mac. The web still draws "Due today" as a tide chip. The change has no What's New entry or version, and the App Store screenshots show the old matrix.
- **Changed from the plan:** a full-pane wash was the first idea and failed on contrast, so the band replaced it. The iPad capture walk still stops at the sidebar's Archive row, as it did before.
- **Assumptions:** "neutral tags" covers the editor chip and the onboarding sample, not only cards. The plus glyph in the empty prompt stays gray. The pane gets no pigment rule on its top edge.

# Release prep: GSD 4.0.1 (46) (2026-11-15)

Branch `chore/release-4.0.1` here, and the same name in a gsd-taskmanager worktree at `../wt/gsd-taskmanager-apple-4.0.1`. The owner asked for the bump and the What's New update after PR #106 merged, and chose 4.0.1 over a new 4.0.0 build.

## Resuming From Here

- **Done:** bumped to 4.0.1 (46). The web authority, `lib/whats-new/whats-new.json`, has an Apple 4.0.1 entry in web commit `0647099f`. The copy here is byte-identical (md5 `a93fdf6b4efd9bb3dc8fbf30df24516c`) and picks up the web 14.9.0 and 14.9.2 notes. The web gates pass in the worktree: 5,051 tests, typecheck, lint, and build. Here, `swift test` passes 1,220 tests, iPhone, iPad, and Mac Catalyst build clean, and the built app reports 4.0.1 (46). `whatsnew.txt` has the fix added to the owner's in-progress 4.0 text and stays uncommitted with their edits. Both branches are pushed: PR #107 here and gsd-task-manager PR #748. The iOS build is uploaded from this branch with `scripts/release.sh --no-bump`. It printed "UPLOAD SUCCEEDED with no errors", Delivery UUID `4ba31226-bffd-4fa9-84ee-e939933498da`.
- **Next (owner):** tag `v4.0.1` on the merged `main` (`d75e788`). Both PRs merged on 2026-11-16: #748 and #107. In App Store Connect, create the 4.0.1 version, attach build 46, paste `whatsnew.txt`, and submit for review.
- **Blocked:** nothing.
- **Open:** the Mac build isn't uploaded, because the owner asked for iOS only. The Android copy of `whats-new.json` is older and isn't part of this.
- **Changed from the plan:** the bump's project regeneration overwrote the owner's uncommitted `GSDWatch.xcscheme` edit. It's restored byte for byte (blob `eb9829b`), and `tasks/lessons.md` has the rule.
- **Assumption:** the 4.0.1 entry isn't notable, like 3.6.1 and 3.6.3, so no post-update line shows.

# iPad matrix: narrower columns (bug report, 2026-11-15)

Merged 2026-11-16 as `5d35b2b` (PR #106, squash). Built on `fix/ipad-matrix-columns` off `fb7d034`. Standard tier: one model rule, two matrix views, tests, and docs. No persistence, sync, or wire change. Record: `docs/2026-11-15-ipad-narrower-columns.md`.

The owner reported that Columns works on the Mac and does nothing on the iPad. A 13-inch iPad in landscape with the sidebar open gives each quadrant 480 points, and a second column needed 576. The owner approved narrower iPad columns on 2026-11-15.

## Plan

1. Tests first in `MatrixLayoutTests`: the per-platform minimum, column counts at real iPad widths, and when a card keeps its menu button.
2. `MatrixLayout` in GSDModel: a 227-point iPad minimum, the 280-point Mac minimum, and the menu-button rule.
3. `QuadrantCell`: use the platform minimum, and drop the card's menu button under 280 points.
4. `MatrixGridView`: dim the Columns toggle when one column is all that fits.
5. `swift test`, then iPhone, iPad, and Mac Catalyst builds.
6. iPad 13-inch simulator in landscape with the sidebar open: expect two columns.
7. The record in `docs/`, and `spec.md` 6.1.

## Resuming From Here

- **Done:** `MatrixLayout` takes a per-platform minimum, 227 points on iPad and 280 on the Mac. `QuadrantCell` hides the `⋯` button on a card under 280 points and keeps the card a button for VoiceOver. `MatrixGridView` dims the Columns toggle when one column is all that fits. `SwipeRevealMetrics` keeps the iOS 26 swipe row usable on a narrow card. `swift test` passes 1,220 tests. iPhone, iPad, and Mac Catalyst build clean. On the iOS 27 iPad Pro 13-inch simulator in landscape with the sidebar open, each quadrant shows two columns and the capture walk passes. `EscalationFlowTests` passes on iOS 26.5 and iOS 27, and `SavedFlowTests` on iOS 26.5. The owner merged it as PR #106, and `swift test` on the merged `main` passes 1,220 tests.
- **Next (owner):** check a real iPad and the Mac, and answer the two open questions. The fix isn't in 4.0.0 (45), so it ships in the next release.
- **Blocked:** nothing.
- **Open questions:** should a 13-inch iPad in portrait get two columns (a 224-point minimum would do it)? Should the card's metadata row run under the completion disc, so due labels stop truncating on a narrow card?
- **Open:** about half of fresh installs on the iPad simulators launch with the matrix cards deaf to taps, on `main` too (4 of 8 there). The capture walk stops at the sidebar's Archive row on iOS 26.5, and that step wasn't run against `main`. Web parity is still open. The next App Store iPad screenshots will show two columns.
- **Changed from the plan:** the minimum is 227, not the approved 228, because the iOS 26.5 sidebar is 330 points and 228 missed by 2. The swipe-row metrics, the button trait, and the UI test fixes weren't in the plan. The narrow card made each one necessary.
- **Assumption:** portrait stays at one column and the card's layout stays as it is until the owner says otherwise.

# Release 3.9.0 (43) to App Store Connect (2026-11-06)

Branch `chore/release-3.9.0` here and in gsd-taskmanager. 3.7.0 is live on both platforms. 3.8.0 builds 41 and 42 only reached TestFlight, so 3.9.0 is the next App Store version and its notes carry 3.8 too.

## Resuming From Here

- **Done:** gsd-taskmanager #674 adds the Apple 3.9.0 What's New entry, and its test, typecheck, lint, and build gates pass. The copy here is byte-identical (md5 `5e6aa012435964894c3d6704b6140738`). `whatsnew.txt` leads with columns and keeps the 3.8 notes. Bumped to 3.9.0 (43). Both uploads printed "UPLOAD SUCCEEDED with no errors": iOS Delivery UUID `490e1033-cc82-4814-92b3-d8bb95a5b363`, Mac `943df382-0c26-49d4-a02f-6749dd53d9f6`. The App Store Connect API shows both builds VALID. `swift test` passes 328 tests.
- **Next (owner):** merge gsd-taskmanager #674 and this repo's release PR, then tag `v3.9.0` on the merged `main`. In App Store Connect, create the 3.9.0 version on iOS and macOS, attach build 43, paste `whatsnew.txt`, and submit for review.
- **Open:** the Android copy of `whats-new.json` doesn't have the 3.9.0 entry. If #674's wording changes in review, the copy here goes stale until the next build.

# Matrix adaptive columns with a List / Columns toggle (feedback, 2026-11-05)

Merged 2026-11-06 as `3e2a254` (PR #73, squash). Built on `feat/matrix-adaptive-columns` off `d008520`. Non-trivial tier: shared `QuadrantCell`, a new persisted setting. Record: `docs/2026-11-05-matrix-adaptive-columns.md`. Plan: `docs/superpowers/plans/2026-11-05-matrix-adaptive-columns.md`. Mockup: https://claude.ai/artifact/7f79Qky2qJAeKmXFAmeKPc.

## Resuming From Here

- **Done:** `MatrixLayout` in GSDModel with seven tests; `AppGroupDefaults.Key.matrixLayout`; `QuadrantCell` lays cards out in a `LazyVGrid` of as many 280-point columns as fit; a Columns toolbar toggle in `MatrixGridView`, on by default; `spec.md` 6.1 updated. `swift test` passes (328 tests in the largest run). iPhone, iPad, and Mac Catalyst build clean. An iPad simulator smoke on iOS 26.5 showed one column in portrait matching `main`, two in landscape with the sidebar hidden, the toggle switching to the list and back, and a fresh matrix reaching two columns. A fresh Opus review found no Critical issues; its Important items are fixed in the docs or raised to the owner. The owner merged PR #73, and `swift test` on the merged `main` passes 328 tests.
- **Next:** nothing owed in this repo. The change isn't in 3.8.0 (the `v3.8.0` tag is on `d008520`), so it ships in the next release, and the owner decides the What's New line then.
- **Blocked:** nothing.
- **Open:** web parity. The web matrix needs `repeat(auto-fill, minmax(280px, 1fr))` or a line in each repo's `PRODUCT.md` before the next parity audit. Long titles past about 35 characters truncate in a 280-point card. If feedback complains, three title lines in Columns is the suggested fix.
- **Not recorded:** results of the owner's device checks listed in the record.
- **Assumption:** the toggle stays enabled when only one column fits, which is most iPads with the sidebar showing.

# Save the task editor with a keyboard shortcut (issue #39, planned 2026-11-01)

Branch: `feat/editor-save-shortcut` off `origin/main`. Standard tier: about 10 lines of app code, one new UI test file, and docs. No package, sync, or wire change. Record: `docs/2026-11-01-editor-save-shortcut.md`.

## Resuming From Here

- **Done:** ⌘S, `isSaving`, and `canSave` in `TaskEditorView`; `EditorSaveShortcutTests`; the Field Guide row and footnote; `spec.md`. `swift test` 901 tests pass across its five runs. Seven UI tests pass on iPhone 17 Pro Max and iPad Air 13-inch (M4), both iOS 26.5, used because the iPad Pro 13-inch (M5) only has iOS 27.0 here. iPhone, iPad, and Mac Catalyst build clean.
- **Next:** the owner runs the Mac walk (command in the record), hand-checks a real iPad, a held ⌘S, and dead-key composition, then marks the draft PR ready.
- **Blocked:** macOS refused the test runner's UI automation authorization twice ("System authentication is running"), so nothing has run on the Mac beyond a build. `testSavesOnTheFirstPressAfterOpeningByTap` has never run.
- **Open:** the simulators drop the first ⌘ key after a launch, for every shortcut. Cause not diagnosed. Esc does nothing in an edited task editor, though the Field Guide says it closes any sheet.
- **Changed from the plan:** the failing tests answered the unknowns instead of pressing keys by hand, and a failed-save test was added. The plan below stands as written otherwise.
- **Assumption:** the PR is a draft because the Mac is the platform the reporter most likely uses and it's unverified.

## Spec

Pressing ⌘S in the task editor does exactly what tapping Save does, on iPhone with a keyboard, iPad, and Mac Catalyst, with focus in any field.

- Text typed in the tag or subtask field and not yet added gets saved. `save()` already flushes both drafts, so this is the reporter's "after adding a tag" case.
- An empty or whitespace-only title does nothing, matching the disabled button.
- A validation or missing-task failure keeps the sheet open and shows the same message.
- ⌘S does nothing while the "Discard changes?" alert or the dependency picker is up.
- A held or repeated ⌘S saves once.
- The Field Guide lists ⌘S and stops saying something false about typing.

Out of scope: ⌘↩ (see decision), a File menu item, the Saved and smart view editors, and web and Android.

## Decision: ⌘S only (default, owner can change)

The reporter offered either key. ⌘S goes on the visible Save button with one modifier, is the standard Save key on Mac and iPad, and appears in the iPad hold-⌘ overlay. A button takes one shortcut, so ⌘↩ would need a second hidden button, and the Notes field is multi-line, so it has a real chance of conflicting. Adding ⌘↩ later is cheap if anyone asks.

## Plan

1. **Spike the unknowns on iPad and Mac, no commit.** Add the modifier and press it by hand. Record the results in the implementation notes.
   - Does ⌘S reach a toolbar button inside a sheet with focus in Title, Tags, and Notes? If Catalyst doesn't route it, fall back to the hidden-button pattern in `ContentView.swift:132`.
   - Does the default Catalyst File menu already claim ⌘S?
   - Does it fire behind the dependency picker or the discard alert, and does holding it repeat?
   - Does a dead-key or IME composition in progress reach the binding before the save?
   - Report only: do ⌘N and ⌘K fire behind an open editor with edits, and does esc close it? The Field Guide says esc closes any sheet, and Cancel has no `.cancelAction`.
2. **Write the failing test.** Add `ScreenshotTests/EditorSaveShortcutTests.swift`, gated on `TEST_RUNNER_EDITOR_SAVE_SHORTCUT=1`, launching with `--demo-seed`, modeled on `EditorDiscardTests`, and using `app.typeKey("s", modifierFlags: .command)`. Run `xcodegen generate` for the new file. It must fail because the editor stays open.
   - Edit a task, type a tag without Return, press ⌘S: the sheet closes and the tag is there on reopen.
   - ⌘N, type a title, press ⌘S with focus in the title: one new card appears.
   - ⌘N with no title, press ⌘S: the editor stays open.
   - Type in Notes, press ⌘S: the note saved.
   - Discard alert up, and dependency picker up: ⌘S changes nothing.
3. **Implement in `App/Editor/TaskEditorView.swift`.**
   - Add `.keyboardShortcut("s", modifiers: .command)` to the Save button at line 196.
   - Add `isSaving`, as `SavedEditorView` and `SmartViewEditorView` already have.
   - Add `canSave`: non-empty title, not saving, no discard alert, no picker. Use it for `.disabled` and as a `guard` at the top of `save()`.
   - Set `isSaving = false` on all three failure paths in `save()`, including the "no longer exists" return, or a failed save locks the button.
4. **Update the docs.**
   - `App/Help/HelpView.swift`: add a ⌘S row and correct the footnote at line 174, using what the spike found about typing.
   - `spec.md:709`: add ⌘S to the shortcut list.
   - Add `docs/2026-11-01-editor-save-shortcut.md` with the decision and results, like the other dated records.
5. **Verify and open the PR.**
   - `cd GSDKit && swift test`.
   - Build iPhone 17 Pro Max, iPad Pro 13-inch (M5), and Mac Catalyst. Run the new test on both simulators on iOS 26.5, since iOS 27.0 simulators won't boot under Xcode 27.2.
   - Run the new test on Catalyst from an unlocked session. Every `--demo-` launch uses the in-memory store from `docs/2026-10-25-demo-seed-isolation.md`, so it's safe while signed in. Never add this test to `ReleaseReadinessTests`, which uses the live store.
   - Card taps don't register in Mac UI tests (`RefreshBaseline.swift:215`), so on Catalyst the unadded-tag case opens the editor with ⌘N. Saving an edit to an existing task on the Mac gets a hand check with a throwaway task.
   - The PR closes #39.

## Risks

- **No test proves the double-save guard.** A double save wouldn't duplicate the row, because `create` upserts on the same id. It would queue a second sync operation and move `createdAt`. That isn't visible from a UI test and `App/` has no unit test target, so the guard gets a build and a read.
- **The Help footnote may already be wrong.** It says shortcuts are suppressed while typing. ⌘S has to work while typing, and I found no suppression code on the hidden buttons, though I haven't pressed them to confirm.
- **Editors stay inconsistent.** ⌘S won't work in the Saved or smart view editors, which also have a Save button. This follows the issue's scope.
- **Release timing.** This goes out after 3.7.0. It doesn't belong on `chore/whatsnew-3.7.0`.

# Release must-fixes from the Sprint 1 deployment review (2026-10-31)

Branch: `fix/release-must-fixes` off `main` (`b440db8`). Standard tier. Same branch name in `gsd-taskmanager`. Not pushed.

## Resuming From Here

- [x] Reminder Complete and Snooze 1h open the suspended database for their work (`b120ddd`). Proven by a throwaway run against a real suspended file database, one action at a time. Real suspension is process-wide, so the committed tests record the window's order instead.
- [x] Account deletion holds sync throughout and signs out when server tasks were removed (`2b4b800`).
- [x] Version 3.7.0 (40) (`8f9ff31`). Release with `scripts/release.sh --no-bump`, or the script bumps the build again.
- [x] Verify: `swift test` 901 across five runs, iPhone 17 Pro Max, iPad Pro 13-inch (M5), and Mac Catalyst build, nine UI walks on iOS 26.5.
- **Next:** owner pushes and opens the PR, then the hand checks: reminder buttons on a real notification with the app backgrounded, and account deletion with a throwaway account.
- **Not done, by design:** `App/` has no test target, so the sync hold in `SyncCoordinator` and the sign-out in `SessionStore` have a build and a read, no test. `whatsnew.txt` still describes 3.6.3.
- **Assumptions:** 3.7.0 for the version, since this release adds features. On a partial failure the device signs out and signing back in uploads local tasks again before the user retries.
- **Open elsewhere:** web and Android hold no sync during deletion either. From reading only, they have the same shape.

# Matrix card fix and release 3.6.3 (39) to App Store Connect (2026-10-28)

Branch: `chore/release-3.6.3` off `main` (`2854e66`), PR #38. Records: `docs/2026-10-28-matrix-card-stretch.md` and the October 28 section of `docs/2026-10-17-release-readiness.md`.
Source: the owner's review of a Claude desktop fix for a stretched Do First card on iPad and Mac, then the instruction to update the docs, undo the project file changes, refresh the App Store screenshots, bump to 3.6.3 with the next build, push, and upload both platforms. 3.6.1 (38) is live on both.

- [x] Review: the spine overlay and the equal-row grid both hold; lopsided iPad captures in `build/screens/lop-*` show each one's part
- [x] Stray Xcode 27.1 project and scheme changes undone (they carried an app-only 3.6.2 (39) bump)
- [x] Docs: new decision record, superseded note on the 2026-10-25 Duo doc, `QuadrantCell` comments
- [x] Verify: `swift test` 288 green, `xcodegen generate` no change, iPhone 17, iPad Pro 13-inch (M5), and Mac Catalyst builds
- [x] Commits: `f8e57d6` fix, `8e30367` screenshots, `cdf27bf` bump
- [x] Screenshots: 6.5-inch 1284x2778, new 6.3-inch 1206x2622, iPad 13-inch 2752x2064, all without alpha
- [x] Pushed; PR #38 open
- [x] iOS upload: `UPLOAD SUCCEEDED`, delivery `d45686c4-97fb-47e2-a53a-6f952d9be79b`
- [x] Mac upload: `UPLOAD SUCCEEDED`, delivery `2a502031-36f6-4bcd-8c7b-732856d28d90`
- [x] Processing state of build 39 read back from the API: VALID on iOS and macOS
- [x] Release record appended to the readiness doc

## Resuming From Here
- Done: the fix, the docs, the screenshots, the bump, both uploads, and the release record, all on PR #38.
- Next: merge PR #38 and tag `v3.6.3`. Then in App Store Connect, create the 3.6.3 version on iOS and macOS, attach build 39, paste `whatsnew.txt`, upload the iPhone and iPad sets from `screenshots/`, and submit for review.
- Blockers: none.
- Assumptions: branch plus PR rather than a push to `main`; the Mac App Store screenshots were not recaptured; the new screenshots stay local until the owner uploads them.

# Release 3.6.0 (37) to App Store Connect (2026-10-26)

Branch: `chore/release-3.6.0` off `main` (`0114c51`). Record: the October 26 section of `docs/2026-10-17-release-readiness.md`.
Source: the owner's instruction to build both platforms, bump the version and build appropriately, and deploy to the iOS and Mac App Stores. The live version on both is 2.2.0; 3.5.0 build 36 was uploaded on October 25 and never attached to a version. PR #34 (Saved) merged after it, so this is a minor bump.

- [x] Preflight: clean `main` in sync with origin, App Store Connect API key in the environment, Xcode 27.1, 288 package tests pass
- [x] Bump: `scripts/bump-version.sh minor` (project.yml and the regenerated pbxproj) to 3.6.0 (37)
- [x] `whatsnew.txt` leads with Saved on both platforms; the rest stays cumulative since 2.2.0
- [x] iOS: archive, export, upload; `UPLOAD SUCCEEDED`, delivery `879aeed0-d021-44d1-8279-19437b3834a1`
- [x] Mac Catalyst: `scripts/release.sh --mac --no-bump`; `UPLOAD SUCCEEDED`, delivery `0679d942-cf38-4f2c-a775-c729c63a0f57`
- [x] Processing state of build 37 read back from the API: VALID on iOS and macOS
- [x] Release record appended to the readiness doc
- [x] Owner's go-ahead for push and PR: branch and tag `v3.6.0` pushed, PR #35 open

## Resuming From Here
- Done: the bump, both uploads, the What's New copy, and the release record; committed on this branch with the local tag `v3.6.0`.
- Next: merge PR #35, then in App Store Connect: create the 3.6.0 version on iOS and macOS, attach build 37, paste `whatsnew.txt`, submit for review.
- Blockers: none. Both builds already show VALID.
- Assumptions: a minor bump because PR #34 is a new feature; the What's New stays cumulative since 2.2.0 because no 3.x version record exists; builds 35 and 36 stay unused.

# Release 3.5.0 (36) to App Store Connect (2026-10-25)

Branch: `chore/release-3.5.0` off `main` (`86d81ea`). Record: the October 25 section of `docs/2026-10-17-release-readiness.md`.
Source: the owner's instruction to bump to 3.5.0 and release both platforms. The live version on both is 2.2.0; build 35 (3.0.0) was uploaded on October 18 and never submitted.

- [x] Preflight: clean `main` in sync with origin, App Store Connect API key in the environment, Xcode 27.1
- [x] Bump: `scripts/release.sh set 3.5.0 36` (project.yml and the regenerated pbxproj)
- [x] iOS: archive, export, upload; `UPLOAD SUCCEEDED`, delivery `24370c4e-37ef-4c0c-a141-26f61f8e80a0`
- [x] Mac Catalyst: `scripts/release.sh --mac --no-bump`; `UPLOAD SUCCEEDED`, delivery `c0e90ef0-d9d9-4207-9a9a-457a41462e66`
- [x] `whatsnew.txt` rewritten for 3.5, cumulative since 2.2.0
- [x] Release record appended to the readiness doc
- [x] Processing state of build 36 read back from the API: VALID on iOS and macOS
- [x] Owner's go-ahead for push and PR: PR #33 merged as `06dca9b`, tag `v3.5.0` is on origin

## Resuming From Here
- Done: the bump, both uploads, the What's New copy, and the release record; committed on this branch.
- Next: the owner gates (push and PR), then in App Store Connect: create the 3.5.0 version on iOS and macOS, attach build 36, paste `whatsnew.txt`, submit for review.
- Blockers: none for the uploads. The processing check is a read of the API and repeats until both builds show VALID.
- Assumptions: 3.5.0 rather than 3.0.1 on the owner's word; the What's New covers everything since 2.2.0 because no 3.0.0 version record exists; build 35 stays unused.

# iPhone Duo: matrix rows in landscape and a large widget (2026-10-25)

Branch: `fix/duo-matrix-rows-and-large-widget` off `main` (`62f868f`). Decisions: `docs/2026-10-25-iphone-duo-matrix-rows-and-large-widget.md`.
Source: findings 6 and 7 of the iPhone Duo, iOS 27, and new-device readiness review of 2026-10-24.

- [x] Evidence: content-sized cells (220 pt minimum) in one scrolling page; widget families small and medium; snapshot limit 8
- [x] Finding 6: `MatrixGridView` pins two rows below 760 pt of viewport height; `QuadrantCell(pinnedHeight:)` scrolls its own list
- [x] Finding 7: `systemLarge` added; large shows eight rows at subheadline size
- [x] Finding 6 guard: the pinned cell's inner scroll view takes `scrollBounceBehavior(.basedOnSize)`, so a short list leaves the pull to the page's refresh
- [x] Verify: iPad mini (iOS 27.0, landscape) matrix before (`build/screens/duo-matrix-before`, second row below the fold) and after (`duo-matrix-after`, full 2x2 in view); iPad Air unchanged (`duo-matrix-after-air`, 0 px dark and 82 px light against `editor-bar`); `swift test` 283 green; `xcodegen generate` no project change; iPhone 18 Pro, iPad Air 13-inch (M4), and Mac Catalyst builds clean
- [x] Docs, memory; three commits on this branch (finding 6, finding 7, docs)
- [x] Pushed; PR #32 merged as `86d81ea`; local branch removed

## Resuming From Here
- Done: both fixes, the bounce guard, every verification run, the decision record, and memory; committed on this branch.
- Next: the owner's Device Hub look at the open Duo in landscape and the large widget on a Home Screen.
- Blockers: the Duo inner display and the widget render are owner-checked; the iPad mini walk misses the sidebar's Archive and Settings rows (harness, out of scope).
- Assumptions: a 760 pt threshold; the large widget shows the snapshot's eight rows; no snapshot cap change; pull-to-refresh on a pinned cell is reasoned from Apple's bounce default, not measured.

# iPhone Duo: upside-down portrait (2026-10-25)

Branch: `fix/duo-upside-down` off `main` (`67d28d0`). Decisions: `docs/2026-10-25-iphone-duo-upside-down.md`.
Source: finding 5 of the iPhone Duo, iOS 27, and new-device readiness review of 2026-10-24.

- [x] Evidence: iPhone list has three orientations, iPad list four; nothing in the app reads orientation
- [x] Fix: `UIInterfaceOrientationPortraitUpsideDown` added to the iPhone list in `project.yml`; `xcodegen generate`; plist checked (only the spec and the plist changed)
- [x] Verify: Duo, iPad, and Mac Catalyst builds clean; launched on the Duo; `swift test` 283 green; probe: iPhone 18 Pro refuses upside-down with the list, the Duo simulator ignores programmatic turns (owner-run)
- [x] Docs, lessons, memory; committed on this branch
- [ ] Owner's go-ahead for push and PR

## Resuming From Here
- Done: the change, its verification, the probe, and the decision record, committed on this branch.
- Next: the owner gates (push and PR), then the owner's Device Hub turn on `main` first; close the PR if the open phone already follows.
- Blockers: the Duo simulator ignores programmatic turns, so the only Duo measurement is the owner's.
- Assumptions: shipped under stated doubt (Apple says the inner display ignores the list); the one certain effect is on Home-button iPhones.

# DemoSeed isolation (2026-10-25)

Branch: `fix/demo-seed-isolation`, in the worktree `../.worktrees/gsd-iosapp-demo-seed` (another
session owns the main checkout). Decisions: `docs/2026-10-25-demo-seed-isolation.md`. Source: the
2026-10-24 account wipe by the Mac widths harness; the tasks were restored from the Mac's Trash
the next day.

- [x] Red: `DemoFixturesTests` fails to compile on the missing type (refuses a store with a real task, nothing deleted or queued; seeds 24 into an empty store; a second seed leaves 24)
- [x] Green: `GSDStore/DemoFixtures.swift` holds the fixtures and the guarded `seed(into:now:)`; `App/Support/DemoSeed.swift` is the launch wrapper
- [x] `GSDApp.init`: a `--demo-seed` launch opens `AppDatabase.inMemory()` and uses `SignedOutTokenStore`
- [x] `swift test`: 283 tests, 31 suites green
- [x] `xcodegen generate`; iPhone 18 Pro, iPad Air 13-inch (M4), and Mac Catalyst builds pass
- [x] Smoke: `RefreshBaseline.testCaptureEveryScreen` on the iPhone 17 Pro simulator, light and dark, 14 screens each, both passed; the simulator's on-disk `gsd.sqlite` kept its Sept 7 timestamp, so the demo launch never opened it
- [x] Docs and lessons written; code committed as `32063ed`, docs in the commit after it
- [x] Pushed; PR #30 open against main
- [x] Review of PR #30 (12 findings) resolved 2026-10-25: `HarnessLaunch.isIsolated` (any `--demo-` argument) swaps every shared seam (defaults suite, reminders, Spotlight, share outbox, widget snapshot); the seed refuses any non-empty store and lost its delete loop; failures are loud; the legacy screenshot runner launches isolated

## Resuming From Here
- Done: tests, package type, app wiring, three builds, the simulator smoke, decision doc, lesson, both commits, the main merge, and the review fixes.
- Next: merge PR #30, then remove the worktree (`git worktree remove ../.worktrees/gsd-iosapp-demo-seed`).
- Blockers: none; the merge is the owner's call.
- Assumptions: the guard reads live tasks only (the set the seed deletes); the Mac harness is not re-run on this Mac until the owner chooses to.

# iPhone Duo: Field Guide shortcuts follow the width (2026-10-25)

Branch: `fix/duo-help-shortcuts` off `main` (`316cb8c`). Decisions: `docs/2026-10-25-iphone-duo-help-shortcuts.md`.
Source: finding 4 of the iPhone Duo, iOS 27, and new-device readiness review of 2026-10-24.

- [x] Evidence: one idiom check in the app (`HelpView.swift:289`); the sheet is presented once, from `ContentView`; the editor already takes `compactPresenter`
- [x] Fix: `HelpView(compactPresenter:)`, shortcuts shown on a regular presenter (the Mac always); `ContentView` passes its size class
- [x] Test: `testHelpShortcutsFollowTheRootWidth` (green by construction on iPhone and iPad; red only on the open Duo, which the owner runs)
- [x] Verify: `swift test` 283 green; iOS simulator and Mac Catalyst builds clean; the test passes on iPhone 18 Pro (hidden) and iPad Air (shown)
- [x] Docs, memory; committed on this branch
- [ ] Owner's go-ahead for push and PR

## Resuming From Here
- Done: fix, test, docs, and verification; committed on this branch.
- Next: the owner gates (push and PR), then the owner's run of the test on the open Duo.
- Blockers: the red case needs the open Duo (owner).
- Assumptions: one rule (the presenter's width); no connected-keyboard check.

# iPhone Duo: the editor bar on the outer display (2026-10-25)

Branch: `fix/duo-editor-bar`, stacked on `fix/duo-screenshot-harness` (PR #27 was still open on GitHub when this started; rebase onto `main` once it merges). Decisions: `docs/2026-10-25-iphone-duo-editor-bar.md`.
Source: the new finding in PR #27. Once the task editor's form scrolls on the Duo's outer display, the sheet's title, Cancel, and Save vanish.

- [x] Evidence: every failure dump shows the sheet's `NavigationBar` keeping its frame with no children; the iOS 27.1 SwiftUI interface and Apple's docs read (toolbar minimization, vertical bars)
- [x] Red: `ReleaseReadinessTests.testEditorBarSurvivesScroll` fails on the closed Duo (title, Cancel, and Save gone after one scroll; back after scrolling up) and passes on iPhone 18 Pro
- [x] Root cause confirmed by a one-variable test: iOS 27 bar minimization on scroll; `toolbarMinimizationBehavior(.never, for: .navigationBar)` alone turned the Duo test green
- [x] Fix in `TaskEditorView`, guarded for iOS 27; the test is green on the Duo and still green on iPhone 18 Pro
- [x] Verify: `swift test` 283 green; iPhone, iPad, and Mac Catalyst builds clean; the `duo` walk 14 + 14, the iPhone walk 14 + 14, and the iPad walk 12 + 12, all with zero failures
- [x] Docs, lessons, memory; committed on this branch
- [ ] Owner's go-ahead for push and PR (rebase onto `main` once PR #27 merges)

## Resuming From Here
- Done: root cause confirmed, fix applied and committed, every verification run green.
- Next: on the owner's go-ahead, rebase onto `main` (after PR #27 merges) and open the PR.
- Blockers: the owner gates only (push and PR; the PR #27 merge for the rebase).
- Assumptions: the fix lives in `TaskEditorView` only; the empty vertical strip the sheet reserves on the outer display is a separate follow-up.

# iPhone Duo: screenshot harness (2026-10-25)

Branch: `fix/duo-screenshot-harness`. Decisions: `docs/2026-10-25-iphone-duo-screenshot-harness.md`.
Source: finding 3 of the iPhone Duo, iOS 27, and new-device readiness review of 2026-10-24.
Design approved: `duo` (headless, closed pose, outer display) and `duo-open` (owner unfolds in
Device Hub, inner display, portrait); the empty editor bar seen on the outer display is reported,
not fixed here, if it reproduces on a fresh build.

- [x] Red: the unchanged walk on the closed Duo: 13 failures (no `tabBars` element, idiom picks the wrong walk, editor drag scrolls an already large sheet)
- [x] `RefreshBaseline`: pick the walk by what is on screen; `selectTab` falls back to labeled buttons; `goBack` matches `BackButton`; drag the grabber only when the sheet is not already expanded; drag the sheet away if Cancel is missing
- [x] `capture-screens.sh`: `duo` reboots into the closed pose; `duo-open` waits for the inner display (variation, not brightness); display UUIDs discovered per boot; every Duo PNG pixel-verified (size, no alpha); iPad default moved to the 27.0 iPad Air 13-inch (M4)
- [x] Green: fresh build, `duo` light and dark clean (14 + 14, verified 1398x2034, no alpha); iPhone 18 Pro 14 + 14 and iPad Air 12 + 12, zero failures
- [x] Editor bar re-checked on the fresh build: reproduced (scrolling the form empties the sheet's bar on the outer display); reported in the doc, fix deferred to a follow-up
- [ ] `duo-open`: inner display captured at 2007x2853 after the owner unfolds (the first run waited an hour with the phone closed and timed out, as designed)
- [x] Docs, lessons, memory; harness committed as `c2110ae`
- [ ] Owner's go-ahead for push and PR

## Resuming From Here
- Done: harness committed (`c2110ae`); outer display, iPhone 18 Pro, and iPad Air walks are green; the editor-bar finding is in the doc; `duo-open` ran once with `DUO_WAIT=3600` and timed out because the phone stayed closed.
- Next: when the owner opens the Duo in Device Hub (portrait), re-run `bash scripts/capture-screens.sh duo-harness duo-open`, check for 2007x2853 PNGs with no alpha, and record the result in the doc. Then push and open the PR on the owner's go-ahead.
- Blockers: the inner-display walk and the push both wait for the owner.
- Assumptions: portrait for the inner display; the raw captures are the App Store Connect set, composites stay in the launch kit.

# iPhone Duo: fold state and vertical bars (2026-10-24)

Branch: `fix/duo-fold-state-and-vertical-bars`. Decisions: `docs/2026-10-24-iphone-duo-fold-and-bars.md`.
Source: findings 1 and 2 of the iPhone Duo, iOS 27, and new-device readiness review of the same day.

- [x] Red: `RefreshBaseline.testSelectionSurvivesRootSwap` (Mac widths harness) fails on both swaps
- [x] Green: `PaletteController.carryToCompact()` and `carryToRegular()`, applied from `ContentView` on a size-class change (`04b4a21`)
- [x] Branded title omitted on vertical bars: `brandedNavigationTitle(_:)` is a view modifier over `VerticalBarsReader`
- [x] `SyncStatusChip` renders a `Label` in every state
- [x] `axisBehavior(.horizontalOnly)` tried on the text buttons and removed: the title row exists regardless, and nothing overflowed
- [x] Verify: `swift test`, iPhone Duo, iPad, and Mac Catalyst builds, both Mac widths tests, Duo inner-display captures
- [x] Commit the bars change (`966b90b`); push and the PR wait for the owner

## Resuming From Here
- Done: both fixes are in; the root-swap test is green; the Duo inner display confirms the bars change; iPhone 18 Pro and iPad Air still show the branded title.
- Next: merged as PR #26 (`2d9de92`, 2026-10-25). The Device Hub closed-pose checks (close and reopen with Dashboard in view; delete, then Undo) are still owner-owed.
- Blockers: the closed pose cannot be driven from this shell (no Accessibility for Rex Server; the owner chose to set poses by hand).
- Assumptions: the Browse root maps to the Matrix on opening; text buttons keep their text everywhere.

# Parity port: Apple sync safety, editor merge, and archive sync (2026-10-13)

Source of truth: the claude.ai Project "GSD Task Manager Project", `parity/backlog.md`.
Written without a Swift toolchain (the build session couldn't reach download.swift.org),
reviewed by hand, then tested on a Mac before each push.

- [x] B-04, B-05, B-06: merged as #19 (`4e4963e`)
- [x] B-03: merged as #20 (`3976a05`)
- [ ] B-43: `fix/archive-deletes-server-copy`. Archiving now deletes the server copy, as on web
  and Android. Decision: `docs/2026-10-13-archive-sync-parity.md`

## Resuming From Here
- [ ] On `fix/archive-deletes-server-copy`: `cd GSDKit && swift test`, build iPhone and iPad, push, open the PR
- [ ] After merge, mark B-43 fixed in `parity/backlog.md`
- Follow-ups logged in the backlog, not started: B-42 (edit beats a queued delete), B-44
  (far-future clamp), B-45 (index after delete), D-9, D-10

# iOS 27 / macOS 27 refresh (3.0.0)

Branch: `feat/ios27-refresh`. Brief: `../design_handoff_ios27_refresh/gsd-iosapp.md`
(source review: `iOS 27 Refresh Review.dc.html` beside it). Stance: selective Liquid
Glass. System chrome may take glass; `surfaceCard()`, quadrant washes, sheet content, and
the matrix stay opaque. No token changes, no contract changes.

Prior state: the product video shipped on `video/product-demo` (PR #17 open); its plan
lives in git history at `388d7ef`.

## Phase 0: rebuild and baseline (blocking)
- [x] Toolchain: Xcode 27.0 (27A266a), Swift 6.4, iOS 27.0 SDK and simulator runtime
- [x] `project.yml`: 3.0.0 (34). `SWIFT_VERSION` stays "6.0" (a language mode; the compiler rejects 6.4)
- [x] `cd GSDKit && swift test` baseline green (271 Swift Testing tests, 30 suites)
- [x] Build iPhone, iPad, and Catalyst on the 27 SDK (zero errors, zero project warnings, no source change)
- [x] @State macro sweep: nothing to fix; the macro coexists with the wrapper and every `State(initialValue:)` site compiles
- [x] Scene lifecycle audit: scene-based already; removed the dead `AppDelegate.performActionFor` (pre-scene path)
- [x] Baseline screenshots on all three targets (light and dark): iPhone 14/14, iPad 11/12, Mac 3 (matrix, smart view, dashboard)
- [x] Commit `f5c7fb4`

## Phase 1: Liquid Glass, selectively
- [x] `AppAppearance.configure()`: title attributes only; appearance objects dropped (pixel-identical on iPhone)
- [x] Glass slider extremes: simulator Settings has no Display page; analytic AA check in the doc, `GlassSetting.swift` for the owner's device pass
- [x] `PRODUCT.md`: principle 6, editorial surfaces never take glass
- [x] Catalyst pass: selected-row rule unified, sidebar keeps the system material (experiment in the phase2 captures), menu commands unchanged
- [x] Sidebar: Matrix row carries the four-pigment mark; selected row defers to `.primary` (iPad ink pill, Mac neutral fill)
- [x] Commit `e93efdb`

## Phase 2: new SwiftUI APIs
- [x] `.swipeActions` on the iPad matrix cards inside `.swipeActionsContainer()` (iOS 27); `SwipeRevealRow` stays as the iOS 26 fallback because the floor stays at 26
- [x] `reorderContainer` evaluated and rejected (no stored order; a positional field is a three-repo contract change); see the doc
- [x] Toolbar `visibilityPriority` (search high, Show Completed and Edit low) plus `tabBarMinimizeBehavior(.onScrollDown)`
- [x] Commit (with Phase 3.1, one unit)

## Phase 3: resizable iPhone app
- [x] Root swap: selection and Browse path already shared; the editor sheet moved to the root (`PaletteController.editor`), five per-surface sheets removed
- [x] Fixed geometry sweep: undo window as the tab bar accessory on iOS 26.1+ (`UndoDeleteController`), trend picker `fixedSize`; capture bar, detents, rings already fluid
- [ ] Three window widths plus the mid-session swap on the Mac (`--demo-window` hook, `testCaptureWidths`): code in, run blocked by the locked Mac session
- [ ] Commit

## Phase 4: icon and widget
- [x] Layered app icon `App/AppIcon.icon` (check group first, opaque tiles, dark specializations); live on the iPad Home Screen in both appearances; Clear/Tinted need a device look
- [x] Today's Focus: due-state shape markers (filled overdue, half today, outline later), `widgetRenderingMode`-aware tint; sample rows carry due states
- [x] Catalyst menu bar and Mac widget: not applicable (no status item; the widget extension is iOS only)
- [ ] Commit

## Verification gates (every phase)
- `cd GSDKit && swift test`
- `xcodegen generate`, then build iPhone, iPad, and Catalyst
- Screenshot comparison against the Phase 0 baseline for every touched screen

## Resuming from here
- Done: Phases 0, 1, 2, 3.1 committed (`f5c7fb4`, `e93efdb`, `83887f4`); Phase 3b (undo accessory, geometry, Mac width hook) and Phase 4 (icon, widget) applied and compiling on all three targets; `whatsnew.txt` drafted for 3.0.0
- Next: review the `phase3` captures (iPhone, iPad, widget demo), commit Phase 3b then Phase 4, final three-target build, handoff
- Blocked: Mac captures (`phase2 mac`, `phase3 mac`, `widths`) need an unlocked GUI session; the glass slider extremes need a device
- Assumptions: `xcode-select` points at the Command Line Tools on this machine; every
  xcodebuild call sets `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`


# Local App Store readiness pass (2026-10-17)

Scope: inspect release configuration and existing behavior, fix confirmed issues, verify locally.
Preserve architecture, identity, capabilities, and privacy declarations. No commits or uploads.

- [x] Discover project: shared SwiftUI iOS app with Mac Catalyst, GRDB 7.10.0, optional PocketBase sync.
- [x] Baseline: 281 package tests; iOS Simulator and Catalyst Release builds.
- [x] Reproduce backup-validation/counting bug with two failing regression tests, then fix.
- [x] Full suite after fix: 283 tests, 31 suites.
- [x] First-launch capture, cancellation, editing, and relaunch persistence: iPhone and iPad Release UI tests.
- [x] Confirm duplicate View menus at runtime; consolidate commands into the system menu.
- [x] Unsigned iOS device archive; inspect versions, device families, extensions, privacy manifests.
- [x] Expanded iPhone lifecycle: iOS 27.0 and 26.5; final-source iOS 26.5 rerun passed.
- [x] Final unsigned iOS device and Catalyst archives, and final 283-test package suite.
- [x] Dark iPhone screen walk: 14 captures; inspected editor/dashboard/settings/capture.
- [x] Stop the celebration timeline after its burst and when Reduce Motion is enabled.
- [x] Closed October 18: original iPad context-menu lifecycle passed in about five minutes; XCTest idle waits caused the apparent stall.
- [x] Save final evidence ledger with blockers and exact owner validation steps.

Resuming from here: see docs/2026-10-17-release-readiness.md and build/release-readiness/.
Signed Catalyst Debug/Release builds and normal matrix startup were verified on October 18; see the evidence ledger for runtime coverage and remaining distribution gates.
The live privacy policy omits optional third-party shared-link title requests; owner review is required.


# Release-readiness follow-up (2026-10-18)

Owner is handling certificate/profile reconciliation. Continue locally without commits or publication.

- [x] Prepare shared-link title disclosure in the marketing site's privacy policy; static build and edited-file lint pass. Preserve its existing bun.lock and gallery work.
- [x] Diagnose the iPad context-menu automation wait with process samples; original UI passes. Discard ineffective preview experiment.
- [x] Fix reproduced large-text editor crowding: expanded presentation, one-column quadrant picker, and UI regression.
- [x] Final accessibility audits pass after hiding decorative quadrant heading icons flagged on iOS 26.5; iOS 27 iPhone/iPad largest-text reruns also pass.
- [x] Reverify affected app builds/unsigned archives, 283 package tests, and update the evidence ledger.
- [x] Owner resolved certificate profiles; signed Catalyst Debug/Release builds, signatures, matrix startup/relaunch, menus, and Delete/Undo verified.
- [x] Owner authorized committing readiness fixes and opening a PR on October 18.
- Account/provider flows, physical-device VoiceOver, distribution validation, and App Store Connect state remain separate checks.
# Saved on iOS (2026-10-26)

Branch: `feat/saved-tasks`, isolated checkout `../gsd-iosapp-saved` from `06dca9b`.
Contract: `tasks/spec.md`; approved web behavior and the owner's iOS follow-up.

- [x] Add failing model, wire, migration and backup regression tests.
- [x] Implement Saved storage/wire placement and mapper round trips; package suite passes.
- [x] Add failing transition, active-query, reminder and snapshot tests.
- [x] Implement save, short notes and return through the shared TaskStore.
- [x] Build native Saved, task actions, navigation and search with existing tokens.
- [x] Verify package tests, iPhone/iPad/Catalyst builds and isolated UI walks.
- [x] Commit logical units and document evidence and remaining release steps.

## Resuming From Here

- Done: native Saved, short notes, search, reviewed return and web sync. 730 package
  tests: 729 pass, optional localhost system test skipped in that run and passes
  separately with real PocketBase/web/native clients. Light/dark phone/iPad walks,
  save/delete Undo, all three app builds, backup parity and screenshot review pass.
- Next: review PR/CI after the owner-authorized push, and native release work
  if requested. See `docs/2026-10-26-saved-ios.md` for evidence and review questions.
- Blockers: none for local implementation. Xcode CLI verification was used because
  XcodeBuildMCP tools are unavailable. The referenced OpenWiki quickstart is absent.
- Assumptions: Saved belongs in Browse/Library; iOS 26 minimum and current iOS 27
  system chrome remain; no submission or production data writes in this task.

# Synced-field backfill (2026-10-27)

Branch: `fix/synced-field-backfill` from `a1555bb`. Same branch name on the web.
Contract: `docs/2026-10-27-synced-field-backfill.md`.

- [x] Failing tests: `SyncCursorTests` contract cases, `SyncEngineBackfillTests`.
- [x] `SyncCursor.contractVersion` + `needsBackfill`/`markBackfilled`; `sync()` runs one
      epoch pull with `mergeSameVersion` when the cursor predates the contract.
- [x] Full `swift test`: 738 tests across the package suites, all passing (288 in GSDSync,
      including the 8 new cases). `xcodegen generate` left project.pbxproj unchanged.
- [x] Debug builds with CODE_SIGNING_ALLOWED=NO: generic iOS Simulator, iPad Air 13-inch
      (M4) simulator, and Mac Catalyst all succeed.
- [x] Committed on the branch. Push and PR wait for the owner.

## Resuming From Here

- Done: the fix and its tests; the dated doc explains the bug and the contract.
- Next: the owner's push and PR, paired with the web branch of the same name.
- Blockers: none locally.
- Assumptions: no version bump in this PR; the owner's release script bumps at release.

# Release 3.6.1 (38) (2026-10-27)

Branch: `chore/release-2026-10-27` from `4352ce1`. The owner asked to build and deploy
iOS and Mac with the Saved sync fix; the web deploy is the owner's.

- [x] Pre-bump: `swift test` 738 pass. App Store Connect API read showed 3.6.0
      READY_FOR_SALE on both platforms, so a patch bump.
- [x] `scripts/bump-version.sh patch`: 3.6.0 (37) to 3.6.1 (38).
- [x] iOS upload succeeded: delivery `f0778687-3597-4c0e-83e1-d30f95304a41`, 11,206,423 bytes.
- [x] Mac Catalyst upload succeeded: delivery `b9b864bd-03f1-49c2-83b8-82633e9dbe6a`, 13,141,509 bytes.
- [x] `whatsnew.txt` leads with the 3.6.1 fix; the readiness doc records the upload.
- [ ] Commit the record; push and PR on the owner's go-ahead.
- [x] Owner created the 3.6.1 versions, attached build 38, and submitted both for review (WAITING_FOR_REVIEW).

## Resuming From Here

- Done: both uploads succeeded; the record is written.
- Next: the owner's commit (the session's commit hook blocks it), then push and PR for this record.
- Blockers: none locally.
- Assumptions: patch bump because 3.6.0 is live; the recorded times are the upload
  completion times in UTC, taken from the log timestamps.


## Session identity observation (2026-11-24)

Standard scope: SessionStore and KeychainTokenStore only, plus a focused host probe and receipts.
The existing token store remains authoritative; observed identity changes refresh SwiftUI.

### Resuming From Here

- Completed: payload-free token invalidation, MainActor UI snapshots, weak observer cleanup, direct auth-path refreshes.
- Syntax verification: both Swift files parse; git diff --check and Python probe syntax pass.
- Windows behavioral attempts hit toolchain errors/timeouts; no behavioral pass or negative-control result is claimed.
- Next: mandatory portable probe plus actual app build and account UI acceptance in the single Xcode 27 native gate.
- No server changes, new localization strings, package changes, or CI dispatch from this lane.

- Activation follow-up: GSDApp's existing .active path refreshes SessionStore before foreground sync; two external-store/resume assertions extend the mandatory probe to 13 checks. Runtime evidence remains pending Mac CI.


## Automatic connectivity scheduling probe (2026-11-24)

Standard test-only scope approved by root: actual SyncCoordinator callback scheduling; no production changes.

### Resuming From Here

- Added an eight-case host probe with a controlled monitor and recording engine boundary.
- Coverage: loss/return, repeated statuses, lifecycle cancellation, session loss, pending sign-in decision and deletion holds.
- Windows verification is Python syntax and generated Swift frontend parsing only; Mac behavior remains pending the native gate.
- Native command: python3 scripts/check_sync_connectivity.py; require SYNC_CONNECTIVITY_RESULT passed=8 failed=0.
- No server mutation, package suite rerun, credentials, new engine or CI dispatch from this lane.

- Final Windows syntax receipt: Python and generated Swift parse PASS at 03:14:21 UTC; first parse timeout retained. Mac eight-case runtime remains pending.


## 2026-11-24 — Shared SDK and native completion

Current scoped work and acceptance: [GSD completion](../docs/ai-agent/GSD_COMPLETION_20261124.md). Existing task history above is preserved. Source owner /root uses isolated branch fix/gsd-latest-sdk-completion-20261124; Apple checks and release use Scaleway. SDK, Lorvex and Cloud lanes have separate owners.


## Task workspace — 2026-11-25

- Implemented isolated app navigation, canonical task adapters, selected prerequisite projection and Hanlin presentation tool.
- Added package and native UI acceptance tests; compilation/test execution are pending the coordinator-owned Mac runner.
- Resuming from here: pin final TaskVisualizationKit implementation revision; merge latest accepted integration branch; regenerate Xcode project; run declared checks; proceed through authorized release gates.
- No TestFlight or runtime success is claimed by this source handoff. See docs/ai-agent/TASK_WORKSPACE_20261125.md.

### GSD native validation checkpoint — 2026-11-25

- Canonical source064b050: all17 GSDHanlinAgent XCTest cases and13 Swift Testing contract cases passed on the owned Mac runner, including7 workspace mutation/selection/tool cases.
- The app build exposed an inherited iOS27.1-only toolbar environment reference in the installed iOS27.0 SDK. Added an SDK-specific compilation condition; newer SDK behavior remains intact.
- Resuming from here: regenerate the project on Mac, commit the exact generated output, restage the new source SHA, then run the focused EN/HE iPhone/iPad workspace UI matrix. Archive/upload remains owned by the release coordinator.

### GSD visualization acceptance resumption — 2026-11-25

- Scope: fix the failing UI acceptance harness and verify the existing app contract; source owner /root/gsd_acceptance.
- Root cause confirmed from 1470da6 xcresult: canonical completion stamps updatedAt, the GRDB observer moves the task to the top, and LazyVStack removes its offscreen control. Waiting on its previous position times out.
- The UI test now reacquires and reveals the same stable task ID after reorder, keeping the actual completion assertion and cross-view verification.
- Next: exact-source incremental simulator build and iPhone/iPad × English/Hebrew workspace acceptance on the owned Scaleway workspaces. No successful run or release is claimed yet.

- Expanded existing native acceptance methods to exercise timeline date actions, real quadrant movement, dependency removal/re-addition and duplicate/cycle rejection, plus Hanlin-to-workspace-to-canonical-editor navigation.
- New shared-kit AX controls must be pinned before running these UI methods. Four complete native-release/workspace configurations will be executed fresh; old iPhone/en native evidence is not reused for the changed Hanlin method.
- Added one package regression for SQLite close/reopen, real task observation in all presentations, concurrent external-field preservation, and sync outbox payloads. Agent package total 31 (18 XCTest plus 13 Swift Testing) passed on Mac, including a fresh exact-source execution at 7aaa0c66c91c72f9f4800fc58d9f075fcabf5ed9.

### 2026-11-25 shared workspace acceptance pin

- [x] Pin TaskVisualizationKit 2e6cf68daa8a45c25f128559ffe157203e99be95 after the original 14-test suite passed and all five native views compiled.
- [x] Regenerate the Xcode project with XcodeGen on Scaleway Mac and resolve the exact new revision without changing upstream library code.
- [x] Execute GSDHanlinAgent 31 tests (18 XCTest + 13 Swift Testing), including real SQLite reopen and canonical outbox payload regression, at 93742878545d7eba9ee91c6b96256b2e4afc2902 with Xcode 27.1 / 27A9275.
- [ ] Execute final source-bound iPhone/iPad English/Hebrew acceptance, including new timeline date, dependency and Hanlin entry actions.

### Native interaction checkpoint — 2026-11-25 14:31 UTC

- Exact-source 7aaa0c6 iPhone English run executed all four selected methods: navigation and widget cases passed; Hanlin workspace and graph action cases failed because SwiftUI propagated the root task-workspace identifier to child controls. The complete xcresult and failure hierarchy are retained in native-ui-7aaa0c6/iphone-en-attempt1.
- Shared package owner is fixing the native accessibility containment boundary; no UI acceptance is claimed.
- Added iPad-only actual native cross-column board drag, using observed control frames in either layout direction, with canonical table lane verification. This gesture coverage is pending native execution.

### Native workspace and Hanlin checkpoint — 2026-11-25 17:23 UTC

- e8648f1 with shared kit38ee passed actual iPad English date switch1→0 and canonical Table cleared-date readback, Network pan→Fit→canonical editor, native Board drag and lane readback. The original14-plus4 shared tests had passed.
- The same diagnostic still failed the new Flow connector assertion: the physical endpoint drag panned the canvas and no canonical dependency appeared. Complete native acceptance remains blocked; shared owner has exact frames, before/after screenshots and xcresult.
- Extend the geometry-derived Network pan/Fit gate to iPhone as well as iPad, in English and Hebrew. Physical Board and Flow connector gestures retain the measured iPad branch.
- Add an explicit DEBUG simulator provider-fetch fixture to the existing Hanlin native method: real composer → create_task → production consent → actual created ID → show_task_workspace → actual result card → expand → canonical editor. The demo DB is in memory; durability is proved separately by the real SQLite reopen/outbox test. No synthetic tool result, production credential, provider network request or upstream edit is used.
- Resuming from here: qualify the genuine Hanlin native path, consume the shared Flow correction, execute31 package tests after the factory change, then execute the full13 native-release +4 workspace +2 share cases on the final frozen source. No final release gate is passed yet.

### Hanlin tool execution and connector candidate — 2026-11-25 17:46 UTC

- d7fca3c passed a fresh31 package cases after the factory change and the genuine Hanlin native04 on iPhone English: actual create_task consent, actual result ID, show_task_workspace card, expansion and canonical editor title;1/1 in81.254s.
- The native screenshot showed the composer keyboard hiding much of the embedded workspace. Release focus when sending, and strengthen the existing case to require both the actual inline task and Expand to be physically hittable with the keyboard absent. This presentation correction still needs final native verification.
- Pin the root-reviewed shared connector adapter79d44b68bb3e3ee49a93414487e8c0d1ba4ff0a1 after21/21 package qualification; original upstream libraries remain untouched. Project generated and exact dependencies resolved on Mac.
- Next: unchanged strict iPad physicalconnector→canonicaledge assertion; if successful and visually reviewed, execute all final13 native-release,4 workspace and2 share cases. Keep new31 evidence bound via complete package closure; no reuse of the earlier pre-factory unit execution.


### Full native matrix diagnosis — 2026-11-25 18:40 UTC

- Exact23e4080 native matrix executed17 invocations:13 passed,4 failed,0 skipped. Genuine Hanlin04 passed all4 configurations; both English workspace action flows passed, including real iPad Board/Flow gestures. No final release acceptance is claimed.
- Hebrew phone Board reveal swiped a draggable card instead of the column gutter; the recording showed card reorder without vertical scrolling. Use the observed vertical column's original12pt outer gutter, outside measured draggable chrome, while retaining all visibility and canonical mutation assertions.
- Hebrew iPad Flow's virtual accessibility geometry inherited RTL and opened the wrong canonical task. Pin shared3a1837f7c80c5c4210bf35dd5dfa9afeeff76ea3 after its unchanged21 tests passed; it makes only the physical AX coordinate root LTR and removes the duplicate Board count. Visible card localization and upstream code remain unchanged.
- Native iPad navigation selected an inherited-ID Image instead of the sidebar Cell. Select the unique owning native row, retaining existence and hittability requirements.
- Native signup recorded pasteboard IPC failure and an empty password field. Verify generated-password clipboard delivery and actual secure input length before continuing, with bounded replacement attempts and no credential-bearing predicate text.
- Share post-extension refresh had an immediate identity-bound list hittability failure. Retain a resolving CollectionView query with bounded unique/existence/hittability checks; all8 Add/Cancel/cold-persistence assertions remain mandatory. Native rerun decides this hypothesis.
- Next source-bound gate: full Hebrew iPhone/iPad native/workspace plus Share, then both full English configurations. All13 native,4 workspace and2 Share invocations remain required; no old native credit is reused. Fresh31 package execution remains explicitly anchored to d7fca3c only through complete unchanged target/toolchain/SDK closure.


### GSD final native coordinate qualification and Network RTL (2026-11-25 20:54 UTC)

- Source 593ff0a passed all eight real Share extension assertions and the full Hebrew iPad workspace scenario; final release remains blocked by the Hebrew phone Board reveal and iPad context-coordinate gates.
- Keep the same physical Board gutter, 14-scroll bound and canonical completion visibility. Resolve gestures through the actual native column with measured origin and unit axes, retaining requested/resolved points before strict agreement. Prior event metadata alone did not establish a root cause.
- Keep context backdrop geometry, one tap and five-second dismissal. Capture the native coordinate basis before the agreement guard instead of assuming frame.origin is its origin.
- Pin shared TaskVisualizationKit 2194705871da715eb996ecfeb10f280e1cb0a85e after its unchanged 21 tests passed. The physical Network canvas and nodes share LTR coordinates while labels stay localized; final Hebrew screenshot and pan/Fit/open acceptance remain required.
- Combined native qualification is pending. Original upstream sources remain untouched; no TestFlight completion is claimed.


### Native touch Board and context qualification — 2026-11-25

- Exact c9c4923 completed fresh 31 agent tests and the native build. The full Hebrew iPad workspace, cloud, widget and genuine Hanlin cases passed; the Hebrew phone Board reveal and iPad context dismissal remained failures. Original results, recordings and coordinate events are retained.
- The phone's 14 measured gutter gestures reached their actual native points yet reordered cards without scrolling. Consume shared TaskVisualizationKit 1dd5b25597cde45cf3d2ee8e30c5f12fc4babae2 after 27/27 package tests: iOS uses native vertical scrolling and Transferable system lift/drop through the existing canonical callback; original macOS renderer and upstream packages remain unchanged.
- Retain every original completion, dependency, date, five-view and Hanlin assertion. Exercise system lift/drop on phone and iPad with canonical lane readback; ordinary card-centered scrolling must move at least two physically visible cards together while preserving their order, position/lane values and canonical completion state. Grow real editor fixtures only until measured overflow is sufficient, bounded by 12. Verify collapse and visible/hittable expand in every configuration.
- Correct the test coordinate-domain calculation: display-frame offsets are transformed through the measured native basis, with an independent owning-window witness for the context backdrop tap. The prior mapping error is established, but its role in the retained context menu is not proven; keep one tap and the original five-second disappearance gate.
- Reuse the actual b1 1,333-case core execution only through identical complete GSDKit source/dependency/toolchain evidence. Run 31 fresh agent tests and all 13 native-release, four workspace and two Share cases on the next exact source. Native acceptance and TestFlight release remain pending.


### Native Board follow-up and explicit toolchain migration — 2026-11-25

- Exact 42eb0af completed fresh 31 agent cases and its native build under Xcode 27.1. Hebrew iPad native01, the actual cloud test, widget and genuine Hanlin cases passed, including the unchanged single-tap/five-second context dismissal. Hebrew phone native01/03/04 passed. Both workspace scenarios retained strict failures; neither is final acceptance.
- The phone ordinary-scroll observation preserved all six card values/order but moved them uniformly by 302.333 points after a 120-point gesture. Keep the same endpoints and initial 0.05-second contact; use the public slow velocity and 0.2-second final hold so the touched card and neighbor remain measurable. The same at-least-two visible cards, touched-card inclusion, movement, order, lane and canonical state assertions remain.
- Exact iPad recording showed the inner Board context menu opening and returning to its source during the unchanged 0.75-second lift gesture. Consume the shared correction that places the menu and native draggable behavior on the same outer card. Keep the existing destination and canonical Schedule assertion; native success is still required.
- The original Xcode 27.1 installation became unavailable. The release owner explicitly selected verified Xcode 27.0 / 27A266a at /Applications/Xcode.app/Contents/Developer, with no global selection change. Preserve all historical 27.1 receipts separately. Execute a new complete 1,333-case GSDKit suite, including both original real-system opt-ins and verified cleanup, in a fresh owned source snapshot/cache; execute 31 fresh agent cases and the full 13 native-release, four workspace and two Share cases on the final clean source. Do not reuse the b1 compiler evidence for this release.
- The migration scripts retain exact discovery/XML identity matching, all original assertions and append-only evidence. The supplemental product audit now requires the actual 27A266a build identity.
- Final source/pin and compile remain pending the focused shared Flow RTL edge/handle visual correction. Preserve the original 42eb recordings and byte-verified raw-results archive. All final acceptance, visual approval, signing and TestFlight delivery gates remain pending.


### Resume final acceptance — 2026-11-26

- GSD lane ownership transferred to the current coordinator's GSD acceptance worker. The existing owned Oracle worktree and Mac GSD50 lane are retained; older unrelated dirty worktrees are untouched.
- Preserve and commit the reviewed inherited ordinary-scroll velocity/hold correction, raw PNG export and explicit Xcode 27.0 product audit. No product source or GSDKit/agent behavior changes in this checkpoint.
- Execute a new unfiltered 1,333-case core suite and 31 agent cases under Xcode 27.0. These executions retain their actual executed SHA; a later shared-kit/UI-only pin may reuse them only with complete relevant source, manifest, dependency and compiler equality evidence. Final native UI and product gates remain required on the exact final products.
- The shared Flow candidate is owned by the kit worker and is still under native qualification. Final app pin and all 13 native, four workspace and two Share cases follow its qualified receipt. No acceptance or release is claimed by this source checkpoint.

## Resume: final shared visualization pin (2026-11-26T04:40:19.177040+00:00)

- [x] Pin qualified TaskVisualizationKit 798cf6f832abd16715f377ca5a3118ef5ccc9d9d; retain original SwiftFlow/AdvancedKanban/ForceGraph sources and licenses. Qualification receipt: /Users/m1/builds/task-visualization-kit-20261125/native-kit-qualified-798cf6f-xcode27_0-20261126.json, SHA-256 e6554c6167cc2c18c4bc9269553584769ae8cd84107d52d57308daa946de0f32.
- [x] Run the complete, unfiltered GSDKit suite under Xcode 27.0 (27A266a): 1,333/1,333, zero failed/skipped/missing/unexpected, source 88d1153527e1bedd353fa15e2d87f580ee0f25c3. Both genuine system opt-ins ran: live GSD Cloud and original web mapper plus isolated encrypted PocketBase.
- [x] Preserve the first 1,332/1 TLS failure and verify native default TLS trust health 3/3 before the complete second execution. Reuse only the identical 325-file source snapshot, dependency pins and verified 27.0 compilation cache; preserve actual execution SHA.
- [x] Verify original web readback (identity, notes, return/resave and quadrant), retire the owned fixture/backend/reverse tunnel/private credentials, and verify the live-cloud disposable identity set returned to its pre-run state.
- [x] Bind the full core receipt core-release-acceptance-88d1153-attempt2.json (SHA-256 c0bf495e98c590a49407ee6901d857970a41372a93d83981eabd5770b54fe7ef) with the independently reviewed validator 7e9e49674aa29e1e291460854234c2b263c1c646718010fbcd9ecafe9223cda3. A final-source wrapper may reuse it only after exact whole-GSDKit input equality and must not claim another execution.
- [x] Warm unchanged app/SDK compilation on 27.0 before this pin; this earlier build is not final native acceptance.
- [ ] Run fresh final-source Hanlin Agent 31 and final build-for-testing; retain the SDK installation check and all locked dependency checks.
- [ ] Pass all 13 native release invocations, 4 real workspace configurations and 2 Share tests with all 8 assertions on the final pinned source.
- [ ] Review all five task views and genuine Hanlin flow in original iPhone/iPad English/Hebrew captures, then provide the final release proof to the signing/TestFlight owner.

## Resume: explicit Board menu candidate (2026-11-26T05:21:12.622766+00:00)

- [x] Preserve final-source b5f91308f0957a5587fd117cc0e6a4a1f1925b4e build and all31 Agent tests under Xcode27.0. Correct the external evidence parser for SwiftPM's 18 XCTest log identities plus 13 Swift Testing XML identities; retain original logs, XML and interpretation receipts.
- [x] Preserve b5 Hebrew iPhone's four actual passing native methods and original images. The common kit798 iPad Board hold still opened its context menu in the Lorvex host; the remaining GSD matrix was superseded before another simulator or test was started.
- [x] Pin TaskVisualizationKit 1f16b9d85f2023a2b844f43e8010c15e54cd87e4 for final host acceptance: native drag keeps the card body and existing commands use a separate visible44-point Menu. All original upstream libraries remain unchanged.
- [x] Bind provisional candidate receipt /Users/m1/builds/task-visualization-kit-20261125/native-kit-candidate-1f16b9d-host-board-pending-20261126.json (SHA-256 1ed7e2fabdafc402259639a9fb6101835c7c7df3c2887820266f7529a1d8d492): original27 tests passed fresh; complete Flow input/dependency/fixture/compiler equivalence preserves actual798 fourteen-stage native evidence and reviewed originals. This provisional receipt explicitly does not qualify release.
- [x] Retain the complete original1333 Xcode27.0 core execution at88d1153527e1bedd353fa15e2d87f580ee0f25c3 with both genuine system fixtures and verified disposable cleanup; bind only after exact325-file source/dependency/toolchain equivalence.
- [ ] Run fresh31 Agent tests and the native build on this exact final source, using the independently reviewed exact native-identity parser.
- [ ] Obtain final shared Board host qualification; pass all13 native release invocations, four real workspace configurations and two Share cases with all eight assertions on the final source.
- [ ] Review original iPhone/iPad English/Hebrew captures for all five views and the genuine Hanlin path; provide release proof to the signing/TestFlight owner.


## Resume: stable Board drop viewport (2026-11-26T12:10:47.258602+00:00)

- [x] Preserve the prior clean 332ec10 source, products and all original native results. Its English iPad workspace lifted the actual card but returned it to its original lane; callback-only evidence recorded no target or drop callback. Earlier passing cases retain their actual source and runtime attribution.
- [x] Validate the exact four-line full-viewport parent drop target in a separate diagnostic: the complete unchanged iPad workspace passed in 302.526 seconds, with identical realized source/destination points and all 31 compared Board frames. Drop, canonical move, persistence, ordinary scroll, native Flow dependency and reopen assertions all executed. Diagnostic output is excluded from release acceptance.
- [x] Restore every original app and kit byte plus all 465 native product files, verify Agent/Core/shared evidence and prove all four diagnostic markers absent. Preserve the diagnostic raw passing XCTest result, the false image-alias export wrapper, and the append-only original UUID image mapping without rewriting history.
- [x] Pin TaskVisualizationKit 595498a83998f9d052667af886911a6937d36a41 for clean final host acceptance. Original 27 package tests passed under Xcode 27.0 / 27A266a; provisional receipt SHA-256 c9453a3c779dc081397eedac0203fde9343c57df4299f442c0da2cbcfcb4b967 explicitly retains hostBoardPending=true and qualificationUsable=false. Original upstream libraries are unchanged.
- [ ] Run a fresh exact-source 31-case Agent execution and clean native build; verify the final compiled kit implementation and all four diagnostic markers absent.
- [ ] Validate unchanged Core1333/SDK evidence against the final consumed source/dependency/toolchain closure, with truthful execution attribution.
- [ ] Qualify the clean iPad workspace against the same original gesture and canonical assertions, then complete the four native configurations, real cloud/Hanlin paths and both Share cases with all eight original assertions.
- [ ] Review all original phone/tablet English/Hebrew images, seal complete source/product/runtime evidence, and hand the final gate to the signing/TestFlight owner. No final acceptance or release is claimed by this pin commit.

## Rich task/reminder content — 2026-11-29

- Owner: GSD app agent; Asana1220994920621397; branch feat/gsd-rich-content-20261129 from released source plus delivery docs8362c8df.
- [x] Inspect actual model/editor/store/wire/reminder flows and original SDK API; freeze optional richContent string/absent-empty wire contract.
- [x] Write behavior-first compatibility tests using existing baseline APIs (backup and remote decode).
- [x] Execute focused baseline red, implement persistence/host/editor/AI actions, and execute focused green.
- [ ] Coordinator native iPhone/iPad English/Hebrew + existing regression/release gates and TestFlight.
- Resuming from here: original SDK owner implements shared document renderer/editor; root owns cloud paths and native budgets. GSD reminders use Task content and existing scoped task-open path. No SDK install, simulator, archive or release performed by this checkpoint.

### Rich-content persistence checkpoint

- Baseline03a60db4 compiled under Xcode27.0/27A266a and both behavior tests failed because backup/wire dropped richContent; exact red evidence /Users/m1/builds/gsd-rich-content-20261129/red-behavior. An earlier fixture delimiter compile failure remains retained separately.
- Implemented optional opaque richContent, v11 SQLite migration for all3 task tables, archive/trash/recurrence/backup preservation, draft dirty tracking, content-pair merge and absent/empty/live-row wire rules. Added focused migration/reopen/outbox/reminder/merge/backup tests; green execution pending.
- Resuming: run focused core green on the leased reused core cache, then finish original SDK host/AI/manual content editor and native acceptance. No app native/signing job authorized in this lane yet.

## RICH02 host checkpoint — 2026-11-29
- Original Hanlin SDK c2590404 (8 products) installed with canonical installer; task/reminder content editor and renderer use the original SDK.
- Added full-document draft undo/redo, safe legacy/future-document behavior, canonical scoped actions, full readable text search, and reset-state AI tools.
- Core persistence/wire focused gate: 49/49 PASS at 3c16d442. Host baseline: 3 expected failures at 48bf711. Final native host and app UI gates pending.
- Build 51 reserved by the coordinator after live App Store Connect readback. No TestFlight delivery claimed yet.

### Native host proof
- PASS: 57/57 native agent tests (31 Swift Testing + 26 XCTest), no skips, at c881c65 with original SDK c259. Includes all 39 prior agent tests and 18 rich-content cases.
- Final SDK 0452 projection, local table acknowledgement, and approval-copy deltas add four targeted cases (61 expected); final proof pending.
- GSDScreenshots / GSDScreenshotTests / RichTaskContentTests cover six original templates, full document Undo/Redo, original table and form state save/reopen, no render-side mutation, and an explicit canonical task action. Coordinator owns iPhone/iPad EN/HE execution and TestFlight build 51.

### Original SDK and native acceptance checkpoint — 2026-11-29

- Final original SDK pin is 0452bec5bf14953020ff247fa6fdaae3509907c3, with the canonical eight-product profile and unchanged original installer digest. The host bootstrap now runs the original portable asset sync helper after successful install, and its read-only check after successful native SDK verification. One lock therefore governs native rendering and cloud authoring.
- Full native agent suite: 61/61 PASS at ca78d89 with final SDK. The subsequent complete 13-case rich-content action suite at a71c999 adds the stale-editor preservation case; 49 unchanged consumer cases are reused, for 62 covered cases. Source/input/receipt hashes are recorded in the coordinator's package-source-witness-f5277f4.json.
- Mandatory native auth/account/sync/deletion gate: 119/119 PASS, zero skips, at f5277f4. Its GuardedServer test double now allows exactly the new rich_content field, matching the real guarded backend; all existing version, conflict and session assertions remain intact. The opted-in cloud test used disposable accounts on the existing production baseline and does not prove rich production deployment.
- Real iPhone evidence identified a nested-sheet lifetime defect. Rich presentation now belongs to the stable TaskEditor/SavedEditor roots, and the reserved new-task identity is State. The original SDK renderer was unchanged. The actual canonical action UI case passes after this fix; mixed-component and all four device/language lanes remain coordinator gates.
- The simulator build and both existing compiled bundle/runtime entitlement audits pass for all five bundles at f5277f4, build 51, version 4.1.0. Receipts are retained under compiled-audit-f5277f4. Distribution archive, production rich cloud activation/readback, complete UI acceptance and TestFlight are still separate coordinator gates at this checkpoint.

## Dependency traversal performance — 2026-12-04

- Owner: gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c, isolated branch perf/gsd-dependency-queue-20261204 from 0f9797b6.
- Reproduce wide shared-prerequisite queue amplification before changing the original graph. Keep API and cycle/missing/duplicate behavior unchanged.
- Add focused semantics regressions; retain existing package/native evidence without replay. Linux probe compiles the exact graph source with a task-value fixture; it cannot claim native GSDModel or UI acceptance.
- Resuming: baseline measurement first, then one queue correction and final comparison. Native/rich/release scope remains with conv-03e23d. No shared SDK, cloud, package/lock or app UI edits.

- Completed: queue cursor + visited-on-enqueue in the original graph. Exact-source Linux 5k query 23109.08 ->44.59 ms, 10k90.34 ms. Original GSDKit native DependencyGraphTests18/18 PASS on isolated Mac2; hashes/commands/logs under docs/ai-agent/evidence/dependency-queue-20261204. No UI/release completion claimed.

## Dependency mutation snapshots — 2026-12-04
- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c. Isolated branch fix/gsd-dependency-current-row-20261204 from4072c795.
- Reproduce stale caller overwrites, duplicate no-op queues and deleted-row resurrection using the actual GRDB repository/queue.
- Limit product change to TaskStore.addDependency/removeDependency; original graph/queue APIs remain. Separate-store simultaneous transactions and native UI are outside this patch.
- Native RED then GREEN using the original GSDKit package on owned Mac2 path with exact delta hashes; do not rerun accepted app/soak suites.

- Completed focused patch: six real GRDB/outbox cases RED (18 assertions), then nine native cases GREEN (six new plus three existing). Only add/remove dependency use current stored rows; no-op duplicates/deletions do not enqueue. Original raw receipts under docs/ai-agent/evidence/dependency-current-row-20261204. Simultaneous post-read writes remain a separately scoped transaction boundary.

## Atomic dependency transactions — 2026-12-04
- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-atomic-dependency-20261204 from4066dc80.
- Deterministic RED: capture two original GRDB snapshots and release the second only after the first whole action, for one store, two stores/one writer, and separate pools/one SQLite file.
- Reuse existing GRDB IMMEDIATE write transaction for current-row/graph validation and outbox update. Preserve generation binding, unbound best effort, Noop queue and original busy policy. Unknown/mismatched queue must fail clearly.
- Scope TaskRepository.swift, existing Store dependency methods and one read-only writer-identity helper in SyncQueueRepository.swift. No schema, app UI, general upsert, global timeout or engine rewrite.

- Completed atomic gate: original six race cases all failed (18 assertions, zero busy retries); corrected native21 tests/25cases PASS, including transaction rollback, queue binding/failure/noop/identity and prior affected9. Raw logs/manifest/commands at docs/ai-agent/evidence/atomic-dependency-20261204. Separate pools observed one SQLITE_BUSY retry in each scenario via explicit testclient; application automatic retry remains unclaimed. No schema/globaltimeout/generalupsert change.

## Dependency-only SQLite contention retry — 2026-12-04
- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-dependency-busy-retry-20261204 from928e341.
- Four total atomic transaction attempts with cancellable10/20/40ms backoff; BUSY/LOCKED only, re-read graph/row/generation each time, no postcommit cancellation check.
- Native actual-held-writer tests use GRDB BEGIN trace, originalimmediateError and no testclientretry: eventualsuccess, exhaustion, cancellation/no delayedwrites, graph/generation revalidation, no duplicatequeue/callback.
- Existing network retry policy is unrelated and not reused. Scope only atomic dependency repository path and focusedtests/evidence; no globaltimeouts/schema/generalupsert/UI.


- Completed: original held-writer RED returned SQLite5; product retry GREEN passed 26 tests / 30 cases in five native suites. All calls use no test-client retry. Success and fresh graph/generation validation took three attempts, cancellation two, exhaustion four with no partial writes. Exact commands, hashes and raw logs in docs/ai-agent/evidence/dependency-busy-retry-20261204. Independent read-only review found no blocking defect.

## Current-row subtask mutations — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-subtask-current-row-20261204 from 1a6ad83. Fresh Asana, Heartbeat, worktree and core-file status checked at 06:39–06:41 UTC.
- Scope addSubtask, toggleSubtask and deleteSubtask using stable child IDs and the existing domain-neutral atomic task/outbox seam. Preserve unrelated current row content, avoid deleted-row resurrection and duplicate no-op writes.
- Generate each new child ID once per action before the retryable transform. Move/reorder, UI, Hanlin host, schema and general upsert remain outside this patch.
- Original native RED then focused GREEN on reserved Mac2 only after its resource check. Preserve raw failures and exact source proofs.

- Native RED reproduced all 17 new cases (44 issues); GREEN passed 10 test functions / 23 cases, including six original affected methods. Only TaskStore product source changed, repository remains byte-identical. Full source hashes, raw logs and commands are under docs/ai-agent/evidence/subtask-current-row-20261204.

## Existing collection limits at the atomic write boundary — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-collection-limits-20261204 from 5c68955. Fresh ownership checked 06:50 UTC.
- Scope only Store addSubtask/addDependency guards using existing FieldLimits and ValidationError. Hanlin already validates title schema; current collection counts are the shipped gap. Editor applies its own trim/truncation; Store retains its existing exact input and Swift grapheme semantics.
- Validate inside current transaction; preserve missing-row no-op, duplicate-before-cap, and original graph-error ordering. Actual GRDB/outbox RED then GREEN includes competing 49-to-50 additions, no mutation on rejected inputs and Unicode boundaries.
- No Validation, Repository, Hanlin, SDK, UI, general validation, schema or global timeout changes.

- Completed: original RED 10 failing / 11 passing parameter cases (52 issues); seven-line current-state guard GREEN 8 test functions / 21 cases PASS. All six 49-to-50 writer races retain exactly one successful addition and one outbox/callback. Original no-op/graph-error ordering and Unicode preserved. Independent review found no blocking defect. Full raw receipts: docs/ai-agent/evidence/collection-limits-20261204.

## Atomic quadrant move — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-quadrant-current-row-20261204 from f7038b4. Fresh ownership/caller audit completed 07:02–07:08 UTC.
- Only Store.move(quadrant) uses unchanged atomic current-row seam; preserve same-quadrant write, Saved state, generation, unrelated fields and no reminder effects. Missing parent becomes no-op.
- Live callers: Matrix, Undo, Watch coordinator, native rich actions and workspace. Only product constructor uses same AppDatabase GRDB task+queue; no production custom wrapper found.
- One ordinary-move generation test fixture may use its real GRDB queue directly; failure-injection tests stay untouched. New explicit unsupported custom queue test fails closed.
- Deterministic native RED/GREEN uses real snapshot scheduling with child-add/delete actions across store/writer modes. No UI/host/Repository edits; timers and unused moveSubtask are deferred.

- Completed: deterministic RED 8 failing / 3 passing cases, 16 issues; original package GREEN 8 functions / 13 cases / 3 suites PASS. Both generation and Saved regressions pass. All six split-read gaps removed without test-client retry; exact native logs and unchanged-repository proof retained in docs/ai-agent/evidence/quadrant-current-row-20261204.

## Atomic timer actions — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-timer-current-row-20261204 from06a4. Live ownership audit07:28:55 UTC, coordinator scope approved.
- Only startTimer/stopTimer and private timestamp-stamping option plus focused actual GRDB tests. Current running entry/Saved guard, one captured new entry ID, one timestamp shared with row, original errors, absent row no-op.
- Repository, TimeTracking, UI/host/reminders unchanged. Saved-transition concurrency and original maxTimeEntries1000 guard remain explicitly OPEN follow-ups.
- Native RED then GREEN only for affected timer/current-state behavior and original regressions, no accepted long-suite replay.

- Completed: original RED11 failing/2 passing cases,44 issues; original native GREEN10 functions/17 cases/3 suites PASS. Duplicate start/stop now has one success and one existing refusal in all3 writer modes; actual held writer succeeds3 attempts with one interval/outbox/callback. Exact raw receipts retained in docs/ai-agent/evidence/timer-current-row-20261204. Saved-transition race and max1000 remain OPEN.

## Original time-entry count limit — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-time-entry-limit-20261204 from83dbeb. Asana/Git refreshed07:48:12 and live Heartbeat/process ownership07:48:30 UTC; coordinator approved.
- Only startTimer count guard using FieldLimits.maxTimeEntries and original ValidationError, after original TimeTracking.start so existing Saved/alreadyRunning priority stays.
- Actual GRDB regression: current1000 rejection without effects, stale caller,999-to1000 acceptance, error priority, stop nil/empty/visible-note behavior. Repository, TimeTracking, UI and Saved transition methods stay unchanged.

- Completed: clean original RED one failing / six passing cases, four assertions; GREEN four functions / seven cases PASS. Three-line guard uses current persisted history and existing error ordering. Initial fixture-only compile error is preserved separately and excluded from product RED. Exact native commands, source transfer and logs: docs/ai-agent/evidence/time-entry-limit-20261204. Saved-transition concurrency remains OPEN.

## Atomic Saved transitions — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-saved-atomic-20261204 from52cd549. Live Heartbeat, Asana, Git and process ownership refreshed08:12:23 UTC; exact scope coordinated with parent.
- Only shipped moveToSaved/returnToMatrix/undoMoveToSaved, private helper return and same-transaction committed-row return from existing repository seam. Preserve public protocol, original errors/no-op/equality, queue payload/generation and bounded retry.
- Prove actual stale races and Undo token corruption RED, normalized snapshot precision, alreadySaved/no-write, deletion refusal, timer interaction, queue rollback and once-only effects. No UI/saveEdits/updateSavedNotes or notification-order redesign.

- Scoped atomic correctness completed: clean original RED 33 failed / 6 passed; first candidate full gate remains FAIL at 45/46 with explicit bounded SQLITE_BUSY; unchanged isolated diagnostic3/3 PASS; one test-only traced follow-up17 functions/46 cases PASS. Product, assertions, parallel callers and retry policy unchanged across candidate phases. Trace measures successful recovery after a95.258ms writer interval, without attributing the earlier untraced failure.
- Preserve all distinct raw logs and sources under docs/ai-agent/evidence/saved-atomic-20261204. Explicit bounded contention, general load acceptance, cross-store async reminder ordering and UI/release remain OPEN. No timeout increase or repeated run-until-pass.

## Atomic current-row snooze — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-snooze-current-row-20261204 from6950deb8. Exact Store-only scope approved after fresh ownership/caller/fixture audit.
- Preserve original interval clamp and Saved/completed semantics; no missing-row resurrection or stale child overwrite. One timestamp and atomic outbox with postcommit effects. Repository, handlers, UI/Watch/general save/focus remain unchanged.
- Focused actual GRDB RED/GREEN including original delete tombstone, advancing clock, queue/row abort and minimal original fixture substitutions. Prior Saved contention limitation remains open.

- Completed Snooze: original RED13/14 failed with24 issues; candidate original-package GREEN15 functions/23 cases PASS. Real-deletion tombstone, child/Saved preservation, one-clock identity and bound queue/row abort with zero effects are proven. Repository unchanged; exact phases and minimal fixture substitutions are documented in docs/ai-agent/evidence/snooze-current-row-20261204. Prior Saved contention and cross-store reminder ordering limits remain open.

## Preserve recovery data on repeated delete — 2026-12-04

- Owner gsd_product / conv-ffe07ff435bd42b8822960d4fe2aed3c; isolated fix/gsd-trash-repeat-preserve-20261204 from7192. Root scope approved; ownership and processes refreshed09:31:28 UTC.
- Only queued GRDBTrashRepository.trash: live row wins, existing recovery row and deletedAt remain byte-identical if no live row, original both-absent caller fallback remains. Queue/generation/Store callbacks/reminders and public protocol unchanged.
- Original-product RED before edit; focused real Store/delete/restore and retention/rollback controls. No recurrence/completion, retry expansion, UI or duplicate-tombstone claim.

- Completed repeated Trash: original RED4/8 cases failed with24 issues; candidate original-package GREEN10 functions/14 cases PASS. Three real Store/writer histories preserve exact recovery bytes and restore latest content; original deletion stamp survives repeat and day31 purge, while live/fallback and queue rollback controls pass. Store/TaskRepository/SyncQueue and all original tests remain unchanged. Exact evidence: docs/ai-agent/evidence/trash-repeat-preserve-20261204.

## Planned-date storage sentinel continuation — 2026-12-05

- Owner conv-a81ecac4a0fd467489df337f56ebd9e5; isolated Mac source c858bbd. Standard bounded fix of the existing representability contract.
- Preserve the seven original failures. Correct only the new neighboring-year control by asserting exact PocketBase wire bytes and applying the existing ISO separator normalization.
- Run that one corrected control on unchanged product, then reject only dates serialized to PocketBase's empty Go instant in the original helper. Run the seven affected cases with the original PocketBase binary and budgets.
- Resuming from here: source correction and focused Linux runtime pending. Prior 9 + 12 + 8 cases stay bound to their original sources. No production activation or app acceptance claimed.


### Next completion cloud boundary — accepted 2026-12-05
- [x] Preserve inherited seven failures and isolate the original wire-format control.
- [x] Unchanged-product neighbor 1/1 PASS; canonical helper guard 7/7 PASS on original PocketBase.
- [x] Preserve raw logs, exact source hashes and complete process closure.
- [ ] Integrate the source with the accepted native planning validator and expose planning writes through the original MCP tool catalog.


### Canonical AI planning — 2026-12-05
- [ ] Expose planned_at and clear_planned through the original MCP and native Hanlin surfaces.
- [ ] Preserve omission, explicit clear, independent deadline, rich content, task identity, receipts and authorization.
- [ ] Verify the original gateway with real private PocketBase; verify native TaskStore on Apple.


## GSD native scroll clearance — c301f032, 2026-12-07
- [x] Preserve exact 57fb652 fresh English failure and both Hebrew provider successes.
- [x] Add measured original launcher scroll-content clearance; toolbar uses native nil margins.
- [x] Retain exact recurring label/no-overlap/action and add final-row reachability for all original launcher modes.
- [ ] Signed build and fresh affected iPhone/iPad English/Hebrew native gates on the new candidate.
- [ ] Existing official browser Continue/cancel/retry/relaunch supplemental acceptance.
- [ ] Archive closed results with verified readback/restore and hand exact-source receipts to root integration owner.

## Original Flow canvas measurement — c301f032, 2026-12-08
- Standard bounded dependency fix: original native failure and PID-linked geometry trace show a zero canvas frame while the host exclusion reaches the shared Kit correctly.
- [x] Preserve the original failing assertions and separate diagnostic263b9c6b/Kit1299bf8a evidence.
- [x] Pin clean TaskVisualizationKit184ecb7c: direct original-canvas geometry observation; unchanged SwiftFlow, inset math, gestures, actions, and viewport.
- [ ] Managed signed build-for-testing and original iPad Flow acceptance with no trace flags.
- [ ] Required affected English/Hebrew, iPhone/iPad and resize coverage; source-qualified integration and encrypted archive.
- Resuming from here: source prepared on a9813875. No new native pass or TestFlight release claimed.

## Resume: original footer-aware Hanlin placement — c301f032, 2026-12-08
- [x] Preserve clean ffd/c26 failurecd742: original158passed,163failed;4exports/17installed/immutable/shutdown verified.
- [x] Read original footer source and decoded video actual19.665s; preserve original instructional footer.
- [x] Review optional Kit geometry callback and rendered-generation/live-route GSD placement; retire empty-filter footer state; original assertions unchanged.
- [x] Exact helper qualification: nine starts/passes, zero failures/skips; receipt15828921, source d8d/c25 unchanged, managed group/lease closed normally. This is not native acceptance.
- [ ] Signed BFT and original Flow with affected profiles before integration/archive/release.


## Dashboard launcher clearance — c301f032, 2026-12-08
- Standard bounded UI fix: one existing Dashboard file, no public API or data changes.
- [x] Preserve original iPad EN01 failure at line418 (b6536b5d), physical closure f0c51fda and the native screenshot9e9d33f2 showing the Schedule value beneath the original launcher. Original04 passed separately.
- [x] Read the original Dashboard, measured host exclusion, Browse clearance, navigation boundary and original assertion before choosing the local viewport policy.
- [x] In the populated Dashboard only, reduce the original ScrollView viewport by its actual global overlap with the visible launcher plus one physical pixel; retain the full existing background. Hidden, toolbar and nonoverlapping launcher states add zero.
- [x] Preserve every Dashboard section/value/action and the entire original CloudRelease test file; no Flow, SDK, Kit, global host padding or duplicated launcher changes.
- [x] Root reviewed exact Dashboard diffcba7c08f and proposal8cad2805; source-only CLEAR. No native pass is claimed.
- [ ] Root integrates separately reviewed additive tests before one managed signed iOS BFT, with unchanged original assertions and budgets.
- [ ] Run the affected original iPad Dashboard and pending profile gates on the actual candidate, retain exact signed/runtime/closure evidence, and update the existing Dashboard task1221277114769909. Native acceptance is pending.

## Resume: additive original MiniMap touch acceptance — c301f032, 2026-12-08

- Root owns isolated test/gsd-minimap-window-acceptance-c301f032-20261208 from13f050f.
- [x] Read original Flow/gesture tests, original TaskGraphView, pinned SwiftFlow MiniMap and Catalyst window hooks.
- [x] Record approved non-trivial scope in tasks/spec.md; preserve original tests/product.
- [x] Add a standalone native MiniMap touch/identity check for all original launcher styles.
- [x] Independent full source review by the GSD native owner; Linux Swift 6.4.3 syntax check passed.
- [ ] Actual Apple test compilation, original-product native execution and per-profile evidence.
- [x] Implement the separate actual Catalyst window scenario using original DemoWindow, with measured bounds and retained original editor draft; full source review passed.
- [ ] Separate managed Catalyst build and actual window execution; iPad window resizing remains unqualified.
- Resuming from here: source-only acceptance work; native owner continues original13f profile gates. No additional native PASS or product fix is claimed.


## Resume: Dashboard full viewport successor — c301f032, 2026-12-08

- [x] Preserve actual 1efca iPad EN01 PASS ed01e6ce/physical25eda340 and screenshot fa9d8dbe; source mapping shows the dynamic outer padding still reserves a full-width bottom band in floatingCapsule mode.
- [x] Preserve iPhone fresh creator failure7abe6561: original45s listapps timed out with empty output, before app install/native; independent61f337 proves all groups/locks closed and owned8D47 Shutdown. No blind retry.
- [x] Record root-authorized full-viewport scope before editing. Current frozen1efca/SDK534/Kit0c7 runtime remains unchanged.
- [x] Root fully reviewed the local scroll-content-only successor and standalone native container/viewport/end-row/editor regression (r2fe5fcc3b/7095cb71). Linux frontend syntax passed; Apple/native acceptance is still pending.
- [ ] Canonical XcodeGen source membership, exact signed BFT and original01 affected four-profile acceptance.
- [ ] Execute the added real native regression and retain actual frame/action/cancel evidence across original launcher styles.
- [ ] Update existing Dashboard task1221277114769909 with current source-qualified results; no release/full21 claim.
- Limitation: content margin enables end reachability; unchanged original01 still decides intermediate legend clearance.


## Resume: Dashboard intermediate legend clearance — c301f032, 2026-12-08

- [x] Preserve exact f042 original01 RED at line418 (2e04a2ab) and independent physical closure599622f4; all10 groups natural, owned device Shutdown,1121/1058/17 images unchanged. No blind retry.
- [x] Personally view actual screenshot3ffb1db4 and read unchanged original36a2, current Dashboard871a, original SDK534 HanlinLauncher66a0 and existing host/footer placementd8d3. SDK placement is explicitly host-owned.
- [x] Record the bounded non-trivial source contract before implementation. Existing f042 source/runtime stays frozen; this worktree alone owns the successor.
- [x] Add actual original-legend anchor metadata and active-route gating, then a collision-only stage on the existing launcher after unchanged footer placement.
- [x] Keep content-end clearance independent of vertical relocation using the existing measured Browse policy; no viewport shrinking or extra UI.
- [ ] Preserve all9 original helper cases and add focused collision regressions; root/independent source review, bounded exact-source qualification, then one managed signed build.
- [ ] Run required original01/full-viewport impacted acceptance on the real successor and preserve every outcome. MiniMap/Catalyst/other pending cells remain separate; no full21/release claim.
- Resuming from here: source draft only; Mac native growth0 and no new device is admitted.

- [ ] Qualify the Dashboard collision draft after the short-root feedback correction: preserve the native failure and first proposal, prove fixed end clearance through the measured lift, then exact helper and native gates.

- [x] Root cfaade5e and independent Native e4c48381 cleared the corrected source. Exact original9 +7 collision +2 margin cases passed18/0/0 in15.099s on Apple SwiftPM (receipt281b4ab5, physicala80aa5b8), original300/jobs1. No app or native UI executed.
- [ ] Canonical source preparation and signed app BFT, then unchanged original01/full-viewport and other affected original host gates on the published candidate.
