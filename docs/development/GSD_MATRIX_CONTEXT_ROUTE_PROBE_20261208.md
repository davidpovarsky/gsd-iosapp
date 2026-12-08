# Matrix context route after two failed native taps

This is an isolated, opt-in test-runner diagnostic based on 8e62146554ab2cffaeb321abe2df0c5ebb8a1740. It is not a product correction or release acceptance.

The frozen EE app remains ee202cebb21f7307bd33507ac2e260d76af9b082, Hanlin SDK53492f1a3bdc837e8d507968326e5e803566cf4b and TaskVisualizationKit3059eb394d5c24594a203bd8fd09d61d34796fcf. No app, framework, gesture, lifecycle, engine, layout or action implementation changes.

## Evidence and finite protocol

The closed two-iteration native result2ffb876731f5bb8d252988223acd2e8f93fb33ab321500050c77fb0435ebdae3 retained three original card-tap failures. All three failed styles also failed the original More actions path, with no late editor. Other lifetimes passed; no fixed style-only cause is established.

The unchanged original eight-second editor assertion stays failed. Only after that failure and an actual original More actions tap with neither Complete nor Delete visible, no late editor, and the same hittable canonical card, a separate opt-in probe performs one original one-second context press. It can inspect the existing Edit action and the same task title. A success cannot rescue the primary assertion or count as shipping acceptance.

The existing openCardMenu helper returns which branch it actually executed. Its predicate, tap or fallback press remain unchanged. This avoids attributing a context press from a separate visibility query. Existing callers may ignore the return value.

The finite plan is4c394c00225c106d7b0ea340e09bb857b072396d0d6228e35640d97ce8295230, reviewed patchd71cb3c37b84c7e9cc4de7e15c94ff75587c47b3db8027eeec013898dbb9427a. The diagnostic requires GSD_MATRIX_POST_FAILURE_MENU_PROBE=1 and GSD_MATRIX_POST_FAILURE_CONTEXT_PROBE=1. Two original repetitions retain the1150-second outer bound and all original assertions and deadlines. Test-only observations can perturb timing.

## Verification and continuation

Source checks preserve every original XCTest assertion line and the complete primary method. Build, new-runner signing, full resource/dependency closure, frozen-app pairing, and all15+2 actual installed image hashes remain required before native execution. Only the independently built runner may replace the runner in a new verified runtime copy. Root reviews the exact bound native controller and admits the owned device. No diagnostic execution or native pass is claimed by this source commit.
