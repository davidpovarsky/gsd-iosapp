# Original Flow canvas measurement

The existing original Flow acceptance still failed on the clean EE source. A separate, opt-in diagnostic build263b9c6b with Kit1299bf8a retained that assertion and recorded the actual AUT PID11237. All nine Kit records showed canvasGlobalFrame equal to zero while the host exclusion was the correct global rectangle (1047,742,145,48). Host, Workspace and Kit observations agree. The precise SwiftUI preference branch responsible for the lost value was not established.

TaskVisualizationKit184ecb7c, based on clean3059eb39, observes the original canvas directly with the single-value onGeometryChange overload and removes the private background preference relay. The installed Xcode27 SwiftUICore interface declares this overload available from iOS16/macOS13; the Kit supports iOS17/macOS14. Original overlay measurements, geometry math, SwiftFlow, task actions, viewport and accessibility remain unchanged. Independent source review:6dbebe5c235a58a8f2c7bb0e7802fb05d3087d2390c5ce9dc10b1085dab6f370.

This app candidate begins at deliverya9813875, not the diagnostic branch. Only the Kit pin, generated project and these progress notes change. Original Flow test source must be byte-identical to the clean EE source, and all geometry tracing must be absent from the compiled app and runner.

Validation is pending: managed signed build-for-testing, exact original native Flow acceptance, affected layout/language/device coverage, and source-qualified integration. The retained RED trace is6850ac9f587032f4fca2317675a4400a0fe941ec04f391a4995ccc3e7e5f700a; it is diagnosis, not a candidate pass. No TestFlight release has been produced from this source.
