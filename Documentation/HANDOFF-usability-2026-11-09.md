# ARBrush handoff

Updated 2026-11-09. Continue the existing project; do not recreate it. Previous modeling record: [Documentation/HANDOFF-modeling-2026-11-04.md](Documentation/HANDOFF-modeling-2026-11-04.md). Earlier surface/recovery records remain linked there.

## Latest actual user feedback / scope

User reports new tools difficult to find/unusual to operate, cannot adjust reference opacity, grid density/structure needs improvement, cannot find arbitrary-position path insertion, does not understand Extrude. Previously recorded: endpoint Snap closure leaves an unsmooth seam; blank canvas in path edit fails to deselect controls. User remains satisfied with the surface effect. Preserve its algorithm, modeling capabilities and input model.

This iteration changes usability and fixes those states, **not new modeling functionality**. No multiplayer, RoomPlan capture, hardware interaction, sculpting or arbitrary surface topology. Never run git/gh, initialize/commit/push/publish, uninstall or erase app data. Work remains in memory; no drawing persistence added. New persisted preferences are grid opacity and dismissal of the extrusion tip; prior language preference retained.

## Operation-chain inspection (code-side, not physical acceptance)

Before changes, traced current UI/state/touch code as an ordinary-user route. The inspection itself does not establish that a person could discover/complete each route:

| Task | Before | Current route |
|---|---|---|
| Rectangle | More → Create → Preset, 3 menu entry layers, then parameter sheet/kind selection, preview/confirm | First-level **Create** menu → Rectangle, 1 menu, no automatic sheet; canvas preview → Confirm. Selection is automatic after confirmation. |
| Move selected object | Properties → Transform (2 panel destinations), then separately close sheet to drag | Context **Transform**, no sheet required; canvas operation card → drag preview → Confirm. Parameters optional. |
| Insert at chosen curve position | Not available: only fixed midpoint in long Properties list; preset conversion separately discoverable | Context **Edit Path** menu → **Add Anchor**, 1 menu; hold on curve for candidate/segment highlight → release inserts. Preset conversion explained/confirmed here if needed. In path-edit mode, Add Anchor is direct. |
| Rectangle extrusion | Properties → Extrude (2 panel destinations); numeric sheet obscured canvas; unexplained drag | Context **Extrude**, no sheet; arrow/handle + short slider + numeric height together on canvas → Confirm. |
| Two-profile loft | Properties → Transform → multiselect/list → back to Properties → Loft panel; object selection mixed with transformation | Context **Select Objects** → one object-list sheet → select 2; valid pair gets Loft within list (or context after Back). Enters canvas preview directly, optional Parameters → Confirm. No transform mode needed. |

Count conventions: menu depth is from main canvas; panel counts are destinations beyond a selected object, not total tap counts. Preset conversion adds one deliberate confirmation. Physical task completion/tap counts/feel still require user observation. Do not call these measured usability results.

## UI / operation state

- Main toolbar remains Brush/Pen/Select, Undo/Redo, tool settings and More. **Create** is a clearly named first-level top entry with Circle/Ellipse, Rectangle/Square and Polygon choices; no row of permanent shape buttons.
- Selected object context: Transform, Edit Path (Edit Anchors / Add Anchor), Extrude, Select Objects, Properties; Loft shown only for a valid selected pair. Horizontal context scroll avoids squeezing all controls into tiny text. Invalid Extrude remains a subdued tappable entry that explains the specific reason. Loft list explains invalid pairs.
- Fill/Stroke and detailed properties stay in Properties, not mixed with creation/transform/construction operations. Optional Parameters sheets have explicit titles and **Back to Canvas**; dismissing/returning does not confirm/cancel the preview.
- Top shows actual operation (create preview / transform / edit path / add anchor / extrusion / loft) plus short feedback. Canvas operation card has consistent lower-left Cancel / lower-right Confirm and optional Parameters. Initial create/transform/extrude/loft does not automatically open a blocking sheet.
- Transform drags/numeric changes are previews. A bounded temporary stack retains up to 64 per-drag steps with local Undo/Redo; Confirm commits each complete drag as one normal history operation. Cancel restores the document from entry and leaves prior global history/redo intact. Tool/operation/language/background changes and app inactivity safely cancel the unfinished transaction. No AR-world transform/reset.
- HUD heights are measured from actual SwiftUI layout. Extrusion handle placement respects HUD/safe-area bounds rather than assuming a screen size. Large dynamic type and both orientations still require real layout review.

## Arbitrary-position path insertion

- `CurveInteraction.swift` searches **selected object's** actual cubic segments with 64 bounded brackets/segment and 12 local t-refinement steps. 24-point screen tolerance; among screen-near candidates (within 1 point of closest), nearer camera depth wins. No hardcoded FOV/screen dimensions; current ARCamera projection/orientation is used. At most 64 nodes, candidate search <=15 Hz plus immediate down/final release queries.
- Add Anchor owns its gesture separately: down/move shows yellow candidate and target segment; release recomputes and confirms. This allows preview before committing, without activating brush/new-pen/node drag. Touch cancel, controls/multifinger intervention, inactive app or lost/freshness-invalid pose do not insert. No hover hardware claimed; preview appears while the finger is down.
- Exact De Casteljau split at hit t in world 3D, including closed last-to-first segment. Affected adjacent handles become manual to stop automatic reshaping; other manual controls stay unchanged. The inserted node is selected, Add mode ends, and the next touch can drag it. One insertion = one Undo. Existing midpoint action remains in Properties as an auxiliary entry.
- Preset conversion is explained/confirmed directly from Edit/Add entry; cancel leaves preset unchanged. Conversion and insertion are independently undoable. Canonical preset definition is removed on conversion. Free extruded profiles may be split while retaining construction and validating planarity; loft results explain that their source profiles/parameters must be edited. This is path boundary insertion, not adding mesh-interior vertices.
- Logs `ADD_POINT confirmed` with segment/t/count/new selected index, not per-frame hit logs. Overlap hit ambiguity within display precision remains a physical test, not a guarantee of intent inference.

## Extrude usability / actual code defect

Code evidence: prior `liveSample` wrote `lastEditTime` and then `moveModelingPreview` ran a second identical throttle against it, skipping ordinary movement frames. Removed inner check; outer 15 Hz throttle + forced release remains. This is a concrete code defect, not a claim it is the sole cause of the user's experience.

- Eligibility checked before entry: one object, closed, >=3 valid points, planar handles/boundary, simple valid contour. Separate messages for open, nonplanar, self-cross/overlap, degeneracy, resource sampling, unsupported loft/type and multi-object selection. No automatic flattening. Error classification improved in PlanarContour; triangulation/extrusion/loft mesh algorithms otherwise preserved.
- Default signed height +0.2 m. Yellow normal-direction arrow with enlarged 36-point visual handle / 48-point hit radius; explicit height-handle drag region, numeric signed height and short slider available simultaneously on canvas. Drag follows displayed arrow direction at 2 mm/point; phone depth does not change extrusion height.
- When the physical normal projects nearly toward/away from the viewer, arrow becomes a labelled upward **screen height widget** (not a claim of a visible projected normal). Both signs still represent the actual contour normal. Need physical check for understandable direction/occlusion.
- Once-per-preference dismissible inline tip: drag height handle along arrow, confirm solid. No additional intro modal. Last valid preview retained on invalid zero/out-of-range value. Cancel retains original object; Confirm keeps canonical contour/extrusion parameter and one history operation. Sources/preset data not silently destroyed.
- Confirmed modeling result returns to single-object selection. Existing caps, concavity support, signed distance limits 1 mm–4 m, geometry limits and source associations remain.

## Reference appearance / structure

Verified before change: PenRenderer used fixed 0.08 cage, 0.18 floor and 0.9 axes; Studio used fixed 0.24/0.10/0.035. Cage spacing was halfExtent/4 while Snap stayed 10 cm. Old “3D ... 10 cm” label therefore misrepresented most visible lines.

- Guides → Reference Grid Opacity slider + percent, 0–100%, one preference shared by camera/studio. Default 40%. Key `ARBrush.referenceGridOpacity`, finite/clamped load; current slider values persist. Does not change any object Fill/Stroke/surface curves/topology.
- Geometry cache and material appearance are separate. Opacity only updates existing ModelComponent materials/visibility; `gridCache` cannot skip it. Hiding/0 opacity retains cached geometry; recalibration/range/dense toggle regenerate only bounded reference meshes. Preview caching also avoids rebuilding unchanged candidate geometry on unrelated appearance changes.
- Default sparse floor main lines, corner verticals and two far-side height rails, **no below-floor cage**. Floor detail is 10 cm within bounded near-origin patch; height rails 0.5 m. Main spacing is 0.5/1/2/4 m for full extents 4/8/16/32 m. Dense 3D lattice is one optional switch; remains above-floor and bounded (<500 logical lines), not many display modes or entities per point.
- Gravity Y, origin/yaw calibration/Pin, world phase and session-only positioning remain. Appearance changes do not move Pin or artwork. Unit readout distinguishes main/fine/height spacing.
- Studio keeps bounded 10 cm/1 m/4 m floor LOD layers, adds reused height-reference geometry, same opacity strength. When regular 3D guide is visible, studio height rails are hidden to avoid coincident duplicate display. Virtual studio floor/background itself is not affected by guide opacity. Normal virtual depth, real-environment occlusion disable/restore and camera tracking remain.
- Snap and visibility/opacity are different states. Calibrated grid still snaps at 10 cm even hidden/0 alpha when Snap on. Before calibration, UI says only anchors are available until grid calibration. Changing display does not toggle Snap/LiDAR. Grid Snap remains full 3D (including below the displayed floor if intentionally targeted); rendering is the part trimmed above-floor.
- Rendering readability, apparent density, near/far flicker, phone FPS and both backgrounds are **not accepted yet**. Line-count tests are only bounds evidence.

## Editing closure / blank taps

Closure code diagnosis: old Select snapping moved an endpoint but never marked its opposite endpoint as a closure target, never entered `closed` or merged duplicate endpoints. Implemented only for a real single-anchor endpoint drag on an open path with >=4 anchors (>=3 after merging), never interior/group/handle drag.

- Snap preview indicates closure; release merges into reused first anchor, preserves incoming final-segment handle, removes duplicate last anchor, calls the same `close()` path as Pen creation, updates automatic cyclic tangents, validates document budget, commits once. Cancel does not close. Invalid closure restores the endpoint drag's starting document.
- Explicit corner on either seam endpoint preserves corner intent. For manual smooth seam, outgoing first handle is retained and incoming arrival handle is aligned oppositely while retaining its own length (not forced equal); only seam handle changes, other manual edits untouched. Collapsed manual handles stay collapsed; explicit Smooth Closing Seam in Properties converts only first seam node to automatic. This action is undoable. Creation close shares manual-seam alignment rule.
- Blank in path edit: single quiet tap clears node/handle selection/highlight/recency, retains object and edit mode. It cannot move the formerly selected point. Object mode blank clears objects. Dragging blank, cancellation, control touch and actual two-finger modifier do not count as blank taps.
- Native recognizer records whether a second modifier finger was actually used and maximum primary travel. Releasing a used modifier retains node set as previously agreed. A quiet no-second-finger modifier gesture is a blank tap; state cancels cleanly on controls/third finger. Actual UIKit ordering and closing-seam feel still require physical acceptance.

## Preserved baseline / limits

Original smooth Fill core unchanged: `SmoothSurface.swift` SHA256 `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`, `FillGeometry.swift` `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`, match pre-turn backups `/tmp/ARBrush-before-usability-20261109` and previous release. No nonplanar boundary flattening or new surface algorithm.

Preserve Brush immediate first dot/tube, relative finger XY + signed phone forward depth, no rotation gate, confirmed world anchors, color/Fill/Stroke, Snap, node multiselect, presets/transforms/extrusion/limited linear loft, pedestal, LiDAR/background/lock recovery, bilingual/system language and original bounded meshes/materials.

Limits unchanged: 1,024 brush samples, 20k aggregate sampled/generated count, 128 objects, 64 paths, 64 nodes/path, 1,024 nodes, 64 global history operations; model front 4,096 vertices/6,144 triangles; global two-sided Fill 65,536 vertices; joined outlines 8,194 vertices/98,304 indices; display updates 15 Hz/final flush. Transform has an additional temporary bounded 64-step history/redo during preview, released on exit. No infinite entities. No save/export/persistent AR location claim.

## Automated evidence vs user acceptance

Seven pure executables passed: SpatialInput, Bezier, Fill, Surface, Modeling, State, **UsabilityChecks**. Existing geometry suites retain baseline nonplanar Fill/concavity/winding/caps/limited loft/transform bounds. Grid tests updated for actual sparse/optional dense structure, not old fixed cage counts.

New tests: perspective arbitrary t (0.273, not midpoint), exact 101-point 3D shape equivalence, nearer overlapping segment, closed last-segment split, merged formal closure, automatic tangent continuity/manual seam lengths/unrelated manual handles/corner retention, no below-floor display across all extents, guide bounds/main spacing vs independent Snap, opacity preference persistence/clamp in isolated defaults suite.

These **do not** automate iOS touch dispatch, transaction UI, numeric keyboard, visual render quality, readability or perceived ease. No physical task has been accepted for this build yet. All new UI uses English/Simplified Chinese String Catalog; dynamic format signatures checked. Actual English/large-font/portrait/landscape panels remain tests.

Compile tests from root (NAME = Bezier / Fill / Surface / Modeling / Usability):
```sh
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift ARBrush/Modeling.swift ARBrush/CurveInteraction.swift Tests/NAMEChecks.swift -o /tmp/ARBrushNAMEChecks
/tmp/ARBrushNAMEChecks
swiftc -O ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
swiftc ARBrush/SelectionPolicy.swift ARBrush/Localization.swift Tests/StateChecks.swift -o /tmp/ARBrushStateChecks
/tmp/ARBrushStateChecks
```

## Physical task groups — wait for feedback between groups

Record each as **found / completed / natural**, plus exact sticking point and actual input log. Do not substitute math for interaction acceptance.
1. First **Create Rectangle → Confirm → Extrude → slider/numeric/handle height → Confirm**, then Undo/Redo. No Properties/parameter sheet should be required. Confirm/cancel preview retains original and no control touch draws. If workflow fails, repair before moving on.
2. Select curve → Edit Path → Add Anchor; preset conversion explained if needed. Hold near chosen non-midpoint, observe candidate/segment, release; node becomes selected and can move. Check endpoint/last closed segment/overlap, cancel, Undo, node cap. Repeat blank tap/drag/control/two-finger distinction and endpoint Snap closure/automatic/manual/corner seam.
3. Guides sparse structure/range/Pin/opacity 0→100%, Snap independent; camera/studio and both languages. Check real phone perspective, clutter, line units and moving around a fixed grid; opacity preference after restart without expecting in-memory artwork retention.
4. Regression selected group transforms + preview Confirm/Cancel/local/global Undo/Redo; two-profile loft short route; lock/unlock/cancellation/background switches with confirmed works. RoomPlan/hardware/topology/multiplayer remain deferred.

### Latest build / installation / launch state

- Existing-project incremental signed Release build succeeded **2026-11-09 19:29:32 EST**. Deep/strict codesign verification passed. Only warning: AppIntents metadata skipped, no framework dependency.
- `/tmp/ARBrushBuild/verified-usability-2026-11-09.json`: current Swift/catalog/project SHA256 and signed executable inventory. All sources predate executable. Compiled English and zh-Hans resources exactly match all **296** bilingual source entries; format arguments match. Surface core hashes unchanged.
- In-place installation succeeded following **19:31:06** on paired iPhone 13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`, bundle `com.ruoyu50.ARBrush`. No uninstall/app-data erase. Do not rebuild for the following device lock.
- Launch attempted **19:31:41**, failed with `com.apple.dt.CoreDeviceError 10002`, `FBSOpenApplicationServiceErrorDomain 1 / RequestDenied`, underlying `FBSOpenApplicationErrorDomain 7 / Locked`: “Unable to launch ... because the device was not, or could not be, unlocked.” This is a device lock, not build/signing evidence of failure.
- Intended console command used diagnostics=1, synthetic self-check=0. Launch failed, so **no active actual-touch console is attached for this version yet**. Error log `/tmp/ARBrush-usability-console-2026-11-09.log`, ended session6986. Prior Nov4 traces must not be treated as this version's physical evidence.
- Asked user to unlock/keep screen awake and reply. Next action after unlock: **launch already-installed current build only**, attach console with same environment, update this section; no reinstall/rebuild unless source actually changed. First physical group: rectangle → extrusion, then wait for found/completed/natural feedback before insertion/grid groups. No current screenshots or physical usability pass claimed.
- After user replied “已解锁”, launched the **already installed** build successfully at **2026-11-09 19:39:42 EST**, PID10178, without rebuilding/reinstalling. Active console session3293, `/tmp/ARBrush-usability-unlocked-console-2026-11-09.log`; diagnostics=1, synthetic self-check=0. This supersedes the earlier no-console state.
- Startup recorded fresh normal pose → cursor visible, then a limited-tracking interval with waiting feedback. Startup is not a usability pass. User is asked to scan until cursor appears and test only rectangle creation → extrusion → confirmation before giving found/completed/natural feedback. No current task outcome received yet.
