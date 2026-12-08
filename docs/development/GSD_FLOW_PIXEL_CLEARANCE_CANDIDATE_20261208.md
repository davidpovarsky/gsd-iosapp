# GSD Flow physical-pixel clearance candidate

## Exact source and preserved failure

This candidate starts from GSD8612d77ac414a988245dc2c8aed62b6613b3f2ad and changes
only the locked original TaskVisualizationKit revision plus this evidence note.
The original Hanlin SDK remains53492f1a3bdc837e8d507968326e5e803566cf4b.
The original app, task engines, host geometry routing, native test assertions,
timing budgets and canvas dimensions are unchanged.

The original Flow case on the frozen8612 app failed at the original deadline.
The test-only7ef runner then recorded full accessibility bounds after that deadline.
This later observation is sequential, not an atomic replay of the failed predicate.

- Native failure receipt: f6bbd41cfbfbe697963c730d7057e384fcbac19b8bfaf1c32ed3d20407153732.
- Geometry attachment:1312accc078c8bc20156bee7b90949f5a5a4f320b2ab9e07d6d839656f848145.
- Independent readback:7607ad8987661da7294a529fe2d6079829687682cc82a53e524bff1997c14ade.

Canvas bottom was779.5pt; Controls bottom was779.534423828125pt.
Launcher top was742pt; MiniMap bottom was742.034423828125pt.
Each boundary error was0.034423828125pt. Full original component sizes and
accessibility hit regions remain authoritative; this candidate adds no UI-test tolerance.

## Original component change

TaskVisualizationKit c26ea9b07345e0950d2849830bb6e8883016d626 is a successor of184.
Both original Controls/MiniMap callers use SwiftUI's actual EnvironmentValues.pixelLength.
The helper keeps one physical pixel inside the available canvas edges and above
an intersecting host launcher without shrinking controls or reserving a footer.
The physical left/right subtree retains its original forcedLTR layout; card text RTL is unchanged.
Collision detection includes the horizontal shift and the swept baseline vertical shift.
The latter fixes the independently reviewed case where a0.5pt baseline move would
otherwise introduce a0.25pt overlap with a previously clear obstruction.
Available space bounds the inset, so a real obstruction that cannot be avoided
remains visible and cannot be disguised through clipping or a replacement control.

Original six helper XCTest cases are unchanged; five focused cases cover actual
fractional bounds, scale, resize/mirroring, limited space and newly reached obstructions.
Exact-source helper qualification and signed native product acceptance remain pending.

## Status

This is a published source candidate, not a successful native release gate.
No test result is inferred from source review, arithmetic, compilation or earlier8612 runs.
A fresh signed build and the unchanged original Flow case must qualify this Kit pin.
The original Matrix intermittent input failure and Lorvex quick-composer trap remain separate.
