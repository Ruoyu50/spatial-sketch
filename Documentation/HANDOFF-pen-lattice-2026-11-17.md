# ARBrush handoff

Updated 2026-11-17. Continue existing project. Previous opacity crash / circular controls / calibration baseline: [Documentation/HANDOFF-axis-opacity-calibration-2026-11-09.md](Documentation/HANDOFF-axis-opacity-calibration-2026-11-09.md); older records linked there.

## Latest scope / actual feedback status

This iteration changes only horizontal axis buttons to **right-swipe** shortcuts, bounded adjustable cubic-cell reference lattice, Pen absolute tap / hold-to-handle creation, and curve-segment selection. Preserve user-approved surface effect and all existing modeling. User's requested flows are requirements, **not feedback that current gesture feel has passed**. No new human acceptance of opacity/recovery/rotation/calibration/this version's Pen or lattice yet.

Never git/gh, repo init/commit/push/publish, project recreation, uninstall/app-data erase, purchase/membership, TestFlight or App Store upload. No future object-pin/topology tools added. Drawings remain **memory only**. Warn before installation/restart; warning given for this update. Language/grid-opacity preferences persist; no drawing save/export or cross-restart AR localization claim.

## Baseline audit / available evidence

- Latest `gridOpacity` remains `@Published private(set)`, normalized **before** assignment via setter, no self-writing didSet. Versioned80% default migration and uncached guide materials retained. Guide opacity directly equals slider reading in camera/studio, independent of Fill/Stroke/Snap/Pin/occlusion.
- Queried device crash domain using supported `xcrun devicectl device info files --domain-type systemCrashLogs`; 225 accessible entries, **zero ARBrush reports returned** at 2026-11-17 retrieval. Files `/tmp/ARBrush-crash-files-20261117.json` and `/tmp/ARBrush-crash-list-20261117.txt`. This is absence of accessible evidence, **not proof of no device crash**. Earlier Nov9 recursion report/evidence remains documented in prior handoff.
- Recovery code and same-world session lifecycle retained. New Pen creation requires active, noninterrupted, nonrecovering, fresh normal frame; no pre-resume cached pose commits. Requested guide display before a usable frame now initializes when a valid normal pose arrives (only if no reference exists); it remains explicitly uncalibrated until user's calibration/Pin. Existing Pin never auto-replaced.
- Original SmoothSurface SHA256 `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`, FillGeometry `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`, unchanged. SpatialInput `b1079fe200ad25b90d0f39bf196bf36abed33485a5ff8ab84c0b191100fab0ef`, unchanged from pre-turn backup. Brush math/relative-finger control unchanged; Pen dispatch intentionally changes below.

## 1. Horizontal axis buttons / right swipe

- X/Y/Z remain horizontal, leading-aligned52-point cells with separate touch ownership; no transform rail. Native UIControl keeps original UITouch/button when sliding over neighbor buttons. Down selects axis at increment0; vertical drag values and per-gesture before snapshot remain.
- `AxisDragDecision` now opens shortcuts for initial **dx>28** with horizontal dominance. Initial vertical movement locks continuous adjustment. Once classified, cannot oscillate between modes. Left swipe no longer opens current shortcuts. Updated instructions/VoiceOver text and tests.
- Enter shortcut restores gesture-start state before signed0/30/45/90/180-degree increment preview. Release valid highlighted target creates one pending history step; miss/cancel restores current gesture's start, not earlier completed previews. Operation-level Confirm/Cancel and per-gesture Undo unchanged. Exact input, World/Local labels, sign control, labelled Angles tap entry and accessibility adjustable actions retained.
- Transient menu is measured against actual safe UIWindow bounds, clamped horizontally/vertically rather than fixed negative offset. Option row can scroll horizontally for dynamic type; hit testing excludes clipped/outside menu targets. Layout change/orientation-width change cancels unfinished axis touch. Leading buttons leave right-swipe space; large fonts/edge/hand readability **still physical tests**.
- No vertical/right-side future layout, no object direct drag/pin added. Center gizmo remains display only.

## 2. Adjustable true volume lattice

Guides retains sparse reference and explicit **Volume Lattice / 立体格架** switch. Enabling it also requests reference display. Separate parameters:
- Full horizontal extent:2/4/8/16/32 m (also affects sparse display).
- Cubic cell spacing:10/25/50 cm or1 m. Above-floor volume height is `min(4 m, horizontal extent)`, shown with actual width×depth×height. All three directions use the same chosen step, forming real cube cells. Sparse mode retains main/fine floor/height reference hierarchy.
- Display parameters live in `LatticeDisplay`, separate from calibrated reference origin/yaw and Snap domain. Renderer uses a display copy of the reference for extent; changing size/spacing does not move Pin/artwork or change Snap10 cm/domain. UI states that Snap range remains that of the calibrated reference. Visible25 cm cell corners therefore need not all coincide with10 cm Snap points.

`VolumeLattice.swift` generates complete X/Y/Z lines at integer multiples of step from fixed reference, world anchored and yaw rotated. Two crossed ribbons per logical line for visibility. One reused volume model, not one entity per cell/point. Above floor only; no camera-relative phase/scrolling. No volume LOD needed because combinations are explicitly bounded, not silently coarsened.

Limits: **1,800 logical lines /3,600 ribbons /14,400 vertices /43,200 indices** for volume; reject before allocating when over.2 m +10 cm =1,323 logical lines allowed;4 m +10 cm =5,043 rejected.4 m +25 cm =867 allowed. Invalid combination preserves previous display and shows required count/limit plus reduce-extent/increase-step guidance. If configuring while sparse, enabling volume also validates. All display parameters checked for allowed finite values.

Dense volume suppresses duplicate near-floor sparse grid; Studio's fixed floor reference lines temporarily do not overlay volume while visible (preference retained, background floor unaffected). Turning volume off restores Studio guide preference. Opacity remains same80% default/exact alpha and updates materials only; display topology/range changes legitimately rebuild bounded reference geometry. Guide helpers independent from actual surface parameter curves/debug triangle topology and LiDAR.

## 3. Pen: absolute tap placement / hold handles

**Final coordinate definition** communicated before implementing:
- Brush remains relative finger XY + existing signed net phone-forward depth behavior.
- Pen uses actual touch point in **ARView UIKit coordinates** as absolute screen XY. Current selected distance is **camera-to-point distance along normalized current ray**, same distance definition as existing ScreenDepthInput (default .35 m, UI .15–4 m, safety .10–8 m), not a new world work-plane tool. Current ARCamera projection/view matrices, orientation and actual viewport; no FOV/screen constants.
- On down, immediate candidate at that ray/distance, optional existing Snap; shared `PenCandidate` data builds both preview and committed path. No first point is formally inserted until release. Idle Pen cursor returns to center standby; confirmed path remains world anchored. Prior last-point-relative candidate/commit branches removed so there are not two Pen placement definitions.

`PenGesture.swift` policy:
- Release before .35 s with <=10-point pre-hold motion: add automatic smooth anchor immediately at last valid candidate, no requirement to hold/move the old center cursor.
- Early drag>10 points cancels this insertion with guidance to hold before dragging; no accidental long stroke/new node.
- At .35 s, lock current candidate world anchor and closure choice. Keep fixed camera-facing plane through it, normal captured at hold activation. Subsequent finger motion edits **tangent**, not anchor/cursor translation. Uses current rays intersecting that fixed plane; subtract current projections of activation-finger and current-finger to avoid a snap offset jump or double camera translation. If finger stays put, difference is0. Camera rotation has no angle gate; invalid/parallel/behind/out-of-range handle intersection retains last valid handle with feedback.
- Once movement>=3 points and vector>=1 mm, create paired opposite handles, node manual smooth, both edited flags true. Returning to zero after a deliberate drag preserves manual collapsed intent. Long hold with no drag confirms an ordinary auto anchor. Handle vector max4 m, plane ray distance .10–8 m; nonfinite/invalid input never generates bad geometry.
- Preview/mesh updates bounded15 Hz with immediate down/final update. Yellow fixed anchor and cyan paired handle preview reuse overlay layers. Closure tap reuses first anchor; deliberate long-drag closure updates only that seam node's paired manual controls before the same formal close operation. No duplicate terminal point.
- One creation gesture is one Undo (`Add anchor` or `Add anchor and handles`); unconfirmed node and handle adjustment are atomic. No separate formal anchor at down/hold threshold to undo accidentally. Future automatic tangents skip edited manual node.
- Cancel, second finger (including controls), control entry, inactive app, interruption/tracking loss/jump discard current candidate only, retain confirmed draft. No automatic continuation. UI viewport/orientation change cancels this unconfirmed Pen gesture instead of mixing coordinate spaces; physical camera rotation alone remains unrestricted. World points already saved never transformed by cursor reset.

Logs `PEN down` with absolute XY/distance, `PEN hold` fixed anchor/closure, `PEN commit` world/count/manual/closed, end/discard; no every-frame per-control entities. Actual native timing, slop feel, plane-tangent behavior while moving phone and cancellation ordering **not accepted until user tests**.

## 4. Path segment selection / existing insertion

- In **Edit Path** only: distinct selected handles (16-point radius), then anchors (18), then actual cubic segment (18). `EditControlHit` handles screen-near ties with positive/nearer depth on selected object; projected-collapsed handles are not forced hit targets. Curve segment uses bounded `CurveInteraction` t-refinement and screen/depth priority. No ever-growing hit tolerance.
- Removed old curve-hit→nearest-anchor fallback. A quiet curve tap selects `CurveLocation(segment,t,world)` after release; dragging a segment does **not** move/transform it. Entire selected cubic segment green highlight; header distinguishes segment/t from anchor/handle. Point/handle drag clears segment selection. Segment selection exits node multiselect rather than mixing incompatible sets; temporary modifier still selects anchors only and preserves its collection on release.
- Context **Insert Here / 此处加点** uses the selected click's actual t and existing De Casteljau split. New point becomes selected. Usual Add Anchor mode still available when not selecting a segment; midpoint action remains auxiliary. Exact curve shape/control flags preserved; one insertion Undo and existing64-node/resource limits. Constructed loft edges are not editable Bezier boundary segments; source/profile rules unchanged.
- Blank tap clears segment/control collection but retains object/edit mode. Object/tool switch, Undo/Redo, deleting/canceling draft repair invalid segment state. Clear removes helpers with paths. Pen creation always creates a point (or Snaps as enabled), never becomes object/segment selection because of proximity.

## Preserved behavior / resource boundaries

Previous nonrecursive opacity80% migration/material cache separation, recovery, half-height `.scrolls`/x dismissal, horizontal-yaw-follow unconfirmed shapes and frozen confirmed shapes, removed default pedestal (no substitute), startup scan/ground/heading/preview/Pin/Skip, optional stable wall heading, world anchoring remain. No actual room boundary framework implemented.

Keep current surface effect, colors, independent Fill/Stroke, presets/transforms/planar concave extrusion/restricted linear loft, path node editing/manual corners/closure, Snap, node/object multiselect, global/pending Undo/Redo, language/system choice, both backgrounds, LiDAR. Memory-only drawings; no default resources deleted.

Original limits retained:1,024 Brush samples,20k aggregate generated/sample count,128 objects,64 paths/64 nodes each/1,024 editable nodes total,64 global/pending history steps,15 Hz/final mesh updates, model4,096 front vertices/6,144 triangles, global two-sided Fill65,536 vertices, one bounded preview, modeled outlines8,194 vertices/98,304 indices. New volume has its own explicit14,400-vertex cap; segment highlight is one reused layer and Pen handles reuse existing layers, not per-point entities. Stable plane store64 retained.

## Future interaction plans — record only, NOT implemented

- Selecting an object then directly dragging moves it within Select tool.
- Future move/rotate axes on right in a **vertical** arrangement, up/down adjustment, **left-swipe** angle menu; this differs deliberately from current horizontal/right-swipe requirements.
- After choosing an axis, dragging object moves along it; explicit cancel-axis-constraint action.
- Long-press object Pin fixes origin/pivot position while still allowing rotation/scale; it must not mean freeze all vertices.
- Distinct object/edit modes; later solid vertex/edge/face selection and selected-face extrusion.

No placeholders/buttons/gesture hooks for these future items added. No external hardware, purchase, RoomPlan or upload work.

## Verification vs actual user acceptance

Nine pure suites passed: SpatialInput, Bezier, Fill, Surface, Modeling, State, Usability, AxisCalibration, **PenLatticeChecks**. Existing surface/concave/cap/winding/limited loft/coordinate/depth/resource tests remain. Updated old axis direction assertions to right.

New suite: absolute Pen reprojection in portrait/landscape; tap/hold/slop locking; preview=commit identity and immutable confirmed baseline; paired manual handles untouched by later auto updates; long-no-drag auto point; closure no duplicate; fixed-plane handle projection; bounded point/control/segment screen/depth priority; selected-t exact101-sample split equivalence; all3 lattice directions/integer phase/independent Snap for every spacing; over-budget rejection; right-swipe lock; menu bounds within narrow/landscape safe rectangles.

These are not native touch timing, user feel, phone movement, UI edge/hand layout or volume optical/performance acceptance. No synthetic drawing enabled on device. Actual test outcomes still pending. New UI uses existing English/zh-Hans catalog; full-message formats, no fragmented translations.

Compile geometry suites NAME=Bezier/Fill/Surface/Modeling/Usability/AxisCalibration/PenLattice:
```sh
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift ARBrush/Modeling.swift ARBrush/CurveInteraction.swift ARBrush/AxisInteraction.swift ARBrush/PlaneStability.swift ARBrush/VolumeLattice.swift ARBrush/PenGesture.swift Tests/NAMEChecks.swift -o /tmp/ARBrushNAMEChecks
/tmp/ARBrushNAMEChecks
```
SpatialInput/State commands unchanged in prior record.

## Physical test groups — one at a time

If previous opacity/recovery/depth fails, fix before new acceptance. Startup calibration can be explicitly skipped while isolating input tests; requires fresh normal camera pose.
1. Pen only: select Pen → tap3 visibly different blank canvas positions, no long hold. Each release adds exactly1 point where candidate appeared. Hold fourth point until fixed indication then drag: anchor stays fixed, paired handles/curve change, release manual. Undo once removes that creation; re-add, then cancel/second finger/control entry/lock interruption must not add duplicates or lose prior points. Long hold with no drag still auto. Brush relative-control regression separately.
2. Edit Path: point/handle priority, tap middle of segment selects full green segment; Insert Here splits at clicked t without shape change. Blank clears, drag segment no mutation, node multiselect/temporary modifier and Undo/Redo; create-mode proximity remains creation.
3. Transform Rotate: horizontal X/Y/Z, vertical adjustment, initial right swipe into signed30/45/90, no axis switch when crossing neighbors, no valid menu target cancels; tap Angles alternative, viewport edges/orientations/dynamic type; per-gesture Undo and overall Confirm/Cancel.
4. Guides: sparse/Volume switch, each spacing with allowed extent (10 cm requires2 m), limit rejection instead of freeze, Pin/world phase stable walking around, Snap10 cm unchanged. Check real cubic depth, density/clutter/FPS in camera and Studio; opacity0↔100 regression. No optical acceptance from line counts.

### Current build / in-place install / launch blocker

- Existing-project incremental Release build succeeded; initial profile absence resolved via **`-allowProvisioningUpdates` for existing development signing**, no bundle/team/project recreation or membership purchase. Later incremental builds succeeded normally. Final executable/source/catalog/project SHA256: `/tmp/ARBrushBuild/verified-pen-lattice-2026-11-17.json`. Deep/strict codesign passed; compiled English and zh-Hans resources exactly match all **375** source entries; format types checked. No app upload/release action.
- In-place install succeeded following **2026-11-17 16:19:15 EST**, paired iPhone 13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`, `com.ruoyu50.ARBrush`. No uninstall/data erase. User was warned before update that in-memory drawings do not survive process restart.
- Launch **16:19:33** failed before app startup: `CoreDeviceError 10002`, `FBSOpenApplicationServiceErrorDomain 1 / RequestDenied`, underlying **`FBSOpenApplicationErrorDomain 3 / Security`**: “invalid code signature, inadequate entitlements or its profile has not been explicitly trusted by the user.” **Not a lock error and not an app crash report.** `/tmp/ARBrush-pen-lattice-console-2026-11-17.log` contains this failure; no current actual-touch console attached.
- Checked the common local causes: embedded development profile `84382155-10c2-4733-9931-b0da2b46dc09` created Nov17, expires **Nov24 20:53:54 UTC**; signing certificate valid through Oct14 2027; device UDID is in profile, Developer Mode enabled, app/team/get-task-allow entitlements match, signing certificate matches authorized profile certificate. This does not prove device-side trust/security approval; exact remaining reason is still to be confirmed on device.
- Asked user to check Settings → General → VPN & Device Management → developer App trust/Verify App state. Wait for reported result rather than repeatedly rebuilding/reinstalling. After actual state change, launch **already-installed** build with diagnostics1/self-check0 and attach a new console. No current screenshot, Pen/axis/volume touch acceptance or restored-tracking result claimed.
- User replied **“已验证”**. Launched the already-installed version successfully **2026-11-17 16:30:04 EST**, PID4729, without rebuild/reinstall. This supersedes the launch-blocked state above. Live console session **95526**, `/tmp/ARBrush-pen-lattice-verified-console-2026-11-17.log`; diagnostics1, synthetic self-check0. Initial startup is waiting for a fresh normal tracking pose; no Pen gesture pass or recovered-pose pass inferred. Asked user to scan until cursor appears (startup calibration may be explicitly skipped) and test only three Pen taps plus one held handle drag, then report actual behavior before next group.
