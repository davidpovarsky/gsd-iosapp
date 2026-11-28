# GSD 4.1.0 (50): verified TestFlight delivery

GSD 4.1.0 (50) was archived, exported, validated by Apple, uploaded, processed as `VALID`, and associated with the existing **GSD Owner Testing** group on 28 November 2026. The final readback reports `IN_BETA_TESTING` for build `f0b8c0da-fcc1-4a9e-898f-f0c4c40b2b88`.

[Open TestFlight in App Store Connect](https://appstoreconnect.apple.com/apps/6838520892/testflight) · [Released source](https://github.com/davidpovarsky/gsd-iosapp/commit/2e758a1d33473fb3f5fbc4ed8b4325533f395114) · [Completed delivery task](https://app.asana.com/1/1219597879016953/project/1220770501963372/task/1220883210518955)

This document records the completed GSD delivery scope. The combined GSD/Lorvex parent task remains open for the unfinished Lorvex acceptance and delivery work. Physical-device acceptance and personal account actions retain their separate evidence requirements.

## Exact delivered identity

| Item | Value |
| --- | --- |
| App Store Connect app | `6838520892` |
| Bundle identifier | `com.itorah.gsd` |
| Version and build | `4.1.0 (50)` |
| Integrated release source | `2e758a1d33473fb3f5fbc4ed8b4325533f395114` |
| Integrated release Git tree | `1f8cae48dbe456ed5ddf111b41431bc367ce717d` |
| Native phone evidence source | `a6d4d78899b990216468cb9d3cec2c11c74a552e` |
| Watch evidence source | `2e758a1d33473fb3f5fbc4ed8b4325533f395114` |
| Hanlin SDK revision | `018981a3af55f4e524c3c3886003991eb243e7c3` |
| TaskVisualizationKit revision | `6aebe22f8b0d9764083628cd26c76442e23d8e64` |
| Apple team | `NA6HPWARQ2` |
| Existing internal group | `791ccd13-9b19-46c4-b1c6-380887f27edb` — GSD Owner Testing |
| Uploaded IPA size | `32,650,396` bytes |
| Uploaded IPA SHA-256 | `432e5193dcba4a0643b922ed4a97d7fa31394972e05ac0a60e11823aecf048fe` |

The preserved IPA is at:

`/Users/m1/builds/gsd-lorvex-integration-20261127/release/gsd-2e758a1-build50-attempt2/export/GSD.ipa`

The documentation commit is separate from the released source. Its parent is the exact released commit; it adds evidence files without changing any of the 1,210 existing tracked source paths. It does not replace the archived source identity with the documentation commit.

## Source applicability and the integrated Watch archive

The phone and Watch evidence came from their actual recorded sources. A whole-tree comparison found 1,207 of 1,210 paths unchanged, including file modes and Git blobs. The only production differences are:

- `Watch/CaptureView.swift`
- `Watch/DoFirstView.swift`
- `Watch/TodayView.swift`

The pinned `project.yml` and generated project assign those files exclusively to `GSDWatch`; the GSD phone target embeds that target. The source projection preserves the unchanged phone, core, SDK, shared Watch, extension, test, package, and support inputs. It grants source applicability without granting a new native execution or changing the source identity in any historical receipt.

The retained source-projection proposal explicitly required a fresh integrated archive. That requirement was met by the actual release: the archive guard verified the three changed Watch source files in the new archive build and checked the five signed targets against the exported IPA. The older phone bundle was never used as proof that it embedded the corrected Watch product.

The unchanged proposal, proof module, and review record are included in [the evidence directory](build50-20261128/). Historical fields such as `newIntegratedArchiveRequired: true` and `releaseReady: false` remain unchanged in that earlier proposal. The later actual release and Apple readback are recorded separately in `release-evidence.json`.

## Actual release results

All times below are UTC on 28 November 2026.

| Gate | Observed result |
| --- | --- |
| Full reviewed acceptance replay | Passed before archive; exact receipt `7f0999b0ab5099e245ec0126dd92d1afb504b5e325519d954722887964729a69` |
| Signed archive | Exit 0 at 22:18:48 |
| IPA export | Exit 0 at 22:18:54 |
| Apple validation | Exit 0 at 22:20:03 |
| Fresh integrated Watch archive guard | Passed before upload |
| Upload | Exit 0 at 22:22:15 |
| Mac execution owner | Passed and closed at 22:22:51 |
| Foreground SSH supervisor | Passed and closed at 22:22:52 |
| Apple processing readback | `VALID`; exact app, version, build, and nonexpired identity verified |
| Existing-group association | One documented POST returned HTTP 204 |
| Association readback | Supported GET filter returned the exact existing group |
| Final beta state | `IN_BETA_TESTING`, observed by 22:43:57 |

The signed archive, export, five-target audit, validation, upload, process closure, and ASC readbacks have distinct preserved receipts. The source/dependency checks remain bound to the original source roles and build window. The complete acceptance graph retains 8,207 distinct referenced paths; the release archive, IPA, dSYMs, and release evidence have a separately preserved 257-member inventory.

The association used Apple's documented [add-builds-to-beta-group endpoint](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-betagroups-_id_-relationships-builds). The controller freshly checked the app, exact build UUID, version, `VALID` state, group ownership/name/type, and existing relationship before attempting one POST. The successful response and subsequent supported group-filter GET are retained. No group was created and no tester membership was changed.

## Evidence and preserved failures

The machine-readable [release evidence index](build50-20261128/release-evidence.json) records the full SHA-256 pins and authoritative paths. The principal receipts are:

| Evidence | SHA-256 |
| --- | --- |
| Full pre-release acceptance | `7f0999b0ab5099e245ec0126dd92d1afb504b5e325519d954722887964729a69` |
| Source projection v2 | `a63d86aff8b344e62b81619e2f59383a0942bf0e0711e5fd82e1434e8f8b330a` |
| Role-specific source manifest | `74b48e138cbd4cfc86f2303acdcc67ebd91967febe352fdfafba98d4961ddfe1` |
| Actual release execution | `03b9fc5ac47cc74cc4e7cacab929c4bcb74dbc1b30e0048075f6bef2c8deaca2` |
| Closed Mac process owner | `2a33d31adb6b88c31d5c5c13cc8574b4eb0fe536c81dc17ceef0b700feb648da` |
| Actual release status | `1dd649f7e95c04071dfaf29050f41671f00e5857e82a9bb0e693cde67224dfc2` |
| Final ASC association/readback | `9e786b4dd5bfae19994fe5a1fd22d3de528daf826b8af7deab983f7a68d12dec` |
| Exact Oracle ASC evidence intake | `eb0062d5a3e1005e2a254e44250f9d872c910a04355c87790769c87e52bbcd3c` |

The first archive attempt failed before export or upload because the signing identity was not visible in the original process session. Its receipt remains `3f2d1d7773bd66055b14cd609bdada43756e1b42e0a2c2e6904bd703c28a5e79`. The reviewed second attempt used the existing identity through the established foreground SSH session. It did not create a key, certificate, keychain, or provisioning identity.

The first ASC readback used an unsupported reverse resource route and received 403. That failure remains `e5f2b8464ddd6430a830d2082ad1ab0972fb5f1cc61620a7ecb7a9d7cef3cc29`. The supported group-filter readback then proved the build was valid but not yet in the target group; that pending receipt remains `8679cb425e0679a114837445142b576f96a72025f8a47be72f8dc17ebc35d6f9`. The subsequent successful association is a separate result. None of those earlier outcomes was rewritten.

## Acceptance boundaries that remain explicit

The retained Watch EN/HE native evidence proves four local checks per language: the localized Watch home, saving the Capture form, the exact capture in the local outbox, and preservation after a cold relaunch. It preserves these false fields:

- `originalSevenCheckAcceptance`
- `uniformProductionSource`
- `physicalWatchAcceptance`
- `reverseTransportAcceptance`

The new integrated archive verifies the released source and embedding. It does not convert the earlier mixed-source simulator evidence into a uniform-source native run or prove physical Watch transport. Personal model `response.completed`, physical installation, and personal plugin consent remain separate acceptance tasks.

There is also a retained visual limitation in the Hebrew iPhone Flow Fit frame: the minimap covers part of the bottom-right card and title. Pan and opening the task were independently verified under the existing interaction criteria. The frame is not described as unobscured or visually perfect. Its original PNG SHA-256 is `6b2a20586efbebae3b7a0e84a22ec829e6749b93ef8ac054382df12e590b94fc`.

## Storage custody after release

After the release owner closed, the resource owner retired exactly four generated GSD cache/intermediate directories. The actual retirement returned exit 0, preserved all 8,207 accepted references and all 257 release members, and observed an increase of `1,097,834,496` free bytes. The removed directories had `1,107,156,992` allocated bytes; the two figures are kept separate because APFS sharing and concurrent work affect physical free space.

The retirement receipt is `699dd975cdf3a23948601a9f37053ad3f2e03706c6b764313997f90657697fc4`. Source, canonical test products, raw native evidence, archive, IPA, and dSYMs remained protected. A later read-only inventory found all 26 GSD simulator UUIDs referenced by the accepted graph already absent; it did not claim a new deletion or additional reclaimed space.

## Resuming the combined delivery

VIZ09, the GSD signed archive and TestFlight delivery task, is complete. The combined parent remains open while Lorvex finishes the preserved same-device Workspace → Matrix → Interaction acceptance, its remaining post-native checks, and build 173 delivery. Physical GSD acceptance is tracked in task `1220773422959000`; personal AI response acceptance is tracked in `1220820292511448`.

This documentation step reuses the completed, hash-bound evidence. It does not rebuild the app, rerun passing native tests, create new simulator evidence, or change the released source.
