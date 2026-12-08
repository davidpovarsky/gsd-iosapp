# Dashboard launcher clearance

## Observed failure

The original iPad English release walk on GSD13f050f failed its unchanged
Dashboard legend assertion at line418. The Schedule value is visibly beneath the
original floating Hanlin launcher in screenshot9e9d33f2. Every legend value was
already reported hittable, so the original conditional scroll loop performed no
swipes. Test04 passed independently in that batch. The batch remains failed;
resultb6536b5d and physical closuref0c51fda are retained. Exact legend AX frames
were not retained, so this change does not claim numeric bounds for that failure.

The Dashboard's own NavigationStack contains its ScrollView. It does not consume
the host's measured launcher exclusion. A margin at the end of the content
cannot keep an intermediate legend outside the launcher footprint.

## Change and bounds

Only the populated Dashboard consumes the existing global launcher exclusion.
An outer GeometryReader measures the original available viewport. The original
ScrollView receives bottom padding equal to the distance from that viewport's
bottom to the visible launcher's top, plus one physical pixel, clamped to the
viewport height. This changes the scroll viewport itself, allowing ordinary
scrolling and accessibility hit testing to observe the unobstructed area.

For container C, launcher L, and the actual pixel length p, the clearance is zero
when there is no L or the rectangles do not intersect. Otherwise it is
min(C.height, max(0, C.maxY - L.minY + p)). The measured outer C is independent of
the padded child, so the inset has no measurement feedback cycle. The existing
host reports nil for toolbar and hidden launcher modes and rejects invalid or
empty launcher bounds.

The existing Surface.paper background remains on the full parent. No fixed bar
or additional launcher is created. All Dashboard sections, values and actions
remain unchanged. Flow, shared Kit, SDK, root padding, account and mutation paths
are untouched.

These are illustrative coordinate cases, not reconstructed failure frames:

| Situation | Container | Launcher | Pixel | Clearance |
| --- | --- | --- | --- | --- |
| Hidden or toolbar | any valid viewport | nil | actual | 0 |
| Outside the viewport horizontally | (0,44,1000,900) | (1100,860,145,48) | 0.5 | 0 |
| Viewport already ends above launcher | (0,44,1376,700) | (1200,860,145,48) | 0.5 | 0 |
| Landscape bottom overlap | (0,44,1376,900) | (1200,860,145,48) | 0.5 | 84.5 |
| Same overlap on the physical left | (0,44,1376,900) | (18,860,145,48) | 0.5 | 84.5 |
| Compact window | (0,88,402,700) | (240,716,145,48) | 1/3 | 72 1/3 |
| Obstruction reaches above viewport | (0,44,1376,900) | (1200,40,145,48) | 0.5 | 900 |

When enough space exists, the scroll viewport ends one physical pixel before
the launcher. In insufficient space the clearance stays bounded by the actual
container height. Window, orientation and launcher changes recompute from the
current geometry without stored frame state.

## Required validation

The full original GSDCloudReleaseUITests.swift remains byte-identical, including
the Dashboard containment/nonintersection assertion, all fixture values and
original waits/actions. No diagnostic gesture or assertion tolerance is added.
The existing source-qualified core, Kit14 and Flow acceptance stays recorded
against its original source; this local Dashboard change does not replace it.

Source review and managed signed Apple compilation precede the affected
original iPad native walk. The new candidate still needs actual visible legend
and original assertion success in English and Hebrew, plus the remaining
source-qualified profile gates. The independently reviewed MiniMap and Catalyst
window test sources may be integrated before a single iOS BFT; their runtime
acceptance is separate. No new Apple/native pass or release is claimed here.

Issue: https://app.asana.com/1/1219597879016953/project/1220770501963372/task/1221277114769909

Root source review read the complete cba7c08f delta and8cad2805 proposal and
independently viewed the original failure image. The bounded source change is
clear for publication and integration. Apple compilation and native acceptance
remain pending; this review is not an execution result.
