# GSD original Model control hit target

## Candidate and evidence

This isolated candidate is based on b1c0b19eee3d16e725c31ef432620900502c021f. The signed Flow source and full Products checkpoint remain frozen in their original workspace.

The only product change is two modifiers inside the existing Model Button label: a minimum width and height from the original HanlinMorphStyle.inputControlHitSize (44 points), followed by contentShape(Rectangle()). The existing send button already gives the input row this height. The original Button action, SDK background focus callback, panel state, model settings, provider/account logic, SDK534 and Kit3059 remain unchanged. No replacement control or gesture is introduced.

Read-only review of SDK534 HanlinMorphComposer.swift (SHA256 49893774c0f99c9f882f16ec8e38084f6bab1956105f1cab2ef530f2bcc9210d) found the focus gesture on a clear background behind input(), rather than a high-priority gesture above the complete panel. Both host adapters supplied a plain caption Text Model button without an explicit rectangular minimum target. A parent-directed Lorvex counterpart investigation observed a real center tap followed by editor focus. That observation motivates the candidate; this source review alone does not prove gesture causality in GSD.

## Earlier GSD pass did not exercise manual opening

The retained GSD provider test on 04844ccd1b9f3a02618eb6cedcd1f35b14adf570 passed, but raw log original-iphone-he-fresh-04844cc.log, SHA256 84964ca6ef00b62434870bc44957ba8cba285132859d3d100624b8eab4775010, contains zero explicit Tap "gsd.assistant.model" Button records. The original test accepts the automatically opened fresh-provider configuration first and taps Model only as a fallback. Its successful provider/tool assertions remain valid within their recorded scope; they do not establish this manual hit path.

## New explicit native gate

The original test04 and all existing Flow/Workspace/Matrix tests are unchanged. A new supplemental test, testOriginalModelControlOpensSettingsManuallyAcrossLauncherStyles, first closes automatic setup. In each of the three original launcher placements it then opens Model manually once with the action panel collapsed and once expanded. Each tap must target the unique enabled/hittable original button, whose measured width and height are at least44 points, and must open the original model settings within the existing five-second deadline. Keyboard focus alone cannot pass. It retains actual frames and before/after screenshots, uses the existing native Cancel/Close actions, and never submits an AI request or OAuth consent.

This is six finite manual actions, not a retry-until-success policy. The test has not run at source publication. Compilation and original native acceptance remain required; no new release or current-source pass is claimed.

The collapsed manual opening records actual keyboard state without imposing an unfocused-editor assumption. The expanded opening retains the original onOpen contract: the editor resigns focus before the same real Model button is tapped. Both original and supplemental test methods retain @MainActor.
