# Multiwindow scene-routing implementation plan

Base: `8ca80385e9df5333af898905268b9f1fe5d0072b`. Branch: `fix/gsd-multiwindow-scene-routing-c301f032-20261210`. Requirement: QL-11-PARALLEL `1221095796301387`.

This records the bounded source implementation and the remaining validation. The pre-edit design was prepared before product changes. Existing task/spec history is preserved. No Apple build, generator, simulator, product test, deployment or source publication has been performed by the author.

## Source changes prepared

- Add only the multiple-scene declaration to the GSD application properties in `project.yml`.
- Retain actual scene identity in the existing `QuickActionSceneDelegate`; queue known-scene routes until the original root/editor is eligible.
- Introduce small `GSDSceneActions` environment/focus values. Move menu, Dashboard and Settings actions to their actual root; retain all existing New Task and navigation shortcuts and add separate New Window access.
- Route Open GSD through the native SwiftUI App Intent scene API. Preserve all other intent bodies and original account/dependency behavior. Keep unresolved legacy pending requests until an unambiguous idle root claims them.
- Route scoped reminder opens through one native scene activation request carrying only the original pending UUID. The selected root retains the original exactly-once inbox consumption and account/dataset resolver. This corrects the first frozen draft's ambiguity when several roots remain active; that earlier draft and its review finding are retained.
- Move launch work into one app-owned task and the original app-aggregate phase handler. Use the existing background database owner across awaited startup work; retain one coordinator and the Catalyst exception.
- Add only the English/Hebrew New Window catalog entry. Retain every original localization value, store, migration, SDK pin and generated source.

## Source checks completed

The isolated patch workspace pins all eleven modified originals to their exact 8ca Git blobs. Complete unified diffs are reversible byte-for-byte for all thirteen product paths. The original app initializer, account/demo wiring, App Intent bodies outside the two declared Open GSD lines, editor/Undo presentation and navigation tails, database lease implementation and About view remain exact where recorded. The reminder inbox's original methods are unchanged; its added accessor exposes only a validated pending identity before scene selection.

These checks establish the scope of the source change. They do not establish Swift compilation, scheduler behavior, OS scene delivery or product acceptance.

## Review and execution sequence

1. Independent review of the frozen routing/menu/App Intent/metadata diff and startup/database-lifetime slice.
2. Address any concrete finding in an additive successor; retain the first source snapshot and its disposition.
3. Publish only the reviewed candidate from the exact expected base. Do not move the frozen c586 acceptance source or an active workload checkout.
4. Under the original Apple host/resource gates, regenerate with XcodeGen and run the impacted iPhone/iPad/Catalyst build and the original multiwindow acceptance route.
5. Execute the focused MW-01–MW-14 cases in the companion specification, including background/startup timing, real 2/3/4 session identity and scoped reminder scene selection. Preserve original assertions and failure evidence.
6. Report actual results and remaining failures. Keep QL-11 open until its complete original acceptance is met.

Current status: **source authored; Apple build and all candidate runtime cases NOT_RUN**.
