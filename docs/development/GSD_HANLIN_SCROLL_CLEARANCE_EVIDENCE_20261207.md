# Native Hanlin scroll clearance — 2026-12-07

Conversation: conv-c301f03200624144b2dfbfffdd80bc58. Owner: /root/gsd_native.
This is a scoped original-host correction. No SDK, store, tool, account, or auth implementation changes.

## Observed failure on 57fb652

The fresh English iPhone profile job_7f0ca3f6106c failed both selected cases. The original navigation case reached Browse and failed its strict no-intersection assertion: the original floating capsule covered the Recurring Tasks row's trailing count. The screenshot is preserved at .native-validation/iphone-en-browse-overlap-57fb652.jpg; original xcresult attachments and recording remain intact. The complete log SHA-256 is a55024803829ef4c51750b0198cbe3b5a9116cd866cf70cb65e4b1c4a058f9cf.

The provider case failed before Send at the existing 10-second stable keyboard/input predicate. Its video shows the keyboard and enabled Send visibly present, while accessibility requests consumed the deadline and the final debug hierarchy contained only the application root. This does not establish a product keyboard defect. The assertion and timeout remain unchanged. New runs will preserve the same strict predicate.

The Hebrew real-provider cases had already passed on fresh iPhone (job_3101e6a81651) and iPad (job_4f1c9cedaec7) at 57fb652, including both real tool results, canonical task identity, original inline and expanded workspace, and editor interaction. The original launcher/draft cases also passed on both families. These are exact-source historical receipts; this host change requires fresh affected layout acceptance before a current-source completion claim.

## Correction

The host measures the original HanlinLauncher and supplies bottom content margins only to native scroll content for floatingCapsule and quickComposer. The viewport/background still extend below the control. There is no fixed AI bar or reserved white strip. toolbarCapsule supplies nil, preserving native system margins. Existing original SDK launcher, presentation controller, draft and task engines are unchanged.

The Browse List receives a stable accessibility identifier. Navigation acceptance now scrolls that actual List until a target is both hittable and disjoint from the actual launcher. It retains the exact localized recurring label, no-intersection, and real destination assertions. It additionally checks the final built-in row and verifies the List viewport extends beneath the floating launcher.

The existing three-mode launcher/draft case retains all original sheet/inspector/draft checks. On iPhone it additionally checks the final Browse row is reachable in all three modes, verifies no floating control remains in toolbar mode, captures the layout, and opens the real Ready to Work destination. Localized names are taken from the shipped catalog.

## Validation status

Source reviewed and diff whitespace check passed. Signed warm-cache build and affected native acceptance are pending at this commit. No release or current 21/21 claim is made here. The prior 21 receipt/source qualification remains in GSD_NATIVE_ACCEPTANCE_REUSE_C301F032_20261207.md and its JSON manifest; prior 1,804-test core receipts remain historical at their recorded source.
