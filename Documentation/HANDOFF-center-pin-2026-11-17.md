# ARBrush handoff

Updated 2026-11-17, center-aim Pen / vertical object rail / object position Pin iteration.
Previous version and deployment history: [Documentation/HANDOFF-pen-lattice-2026-11-17.md](Documentation/HANDOFF-pen-lattice-2026-11-17.md).

## Scope, feedback, safeguards

Continued the existing project after reading README, prior handoff and actual input/model/render/UI code. Textual wireframe hierarchy supplied; no image attachment was available. User reports the current surface effect is very good: preserve it. Earlier “已验证” referred to developer-app verification and successful launch, **not acceptance of these new gestures**. Current requirements are not physical-test results.

Never git/gh, init/commit/push/publish, project recreation, uninstall/data erase, purchase, TestFlight/App Store. No RoomPlan, hardware, shared editing, complete mesh topology or additional modeling tools. Pre-edit backup `/tmp/ARBrush-before-center-pin-20261117/`. No claim of exact restoration of an old version.

Drawings remain **memory only**. Warning given before in-place installation/restart: live drawings will not survive process replacement. Preferences remain in app data; no disk drawing persistence or cross-restart AR localization implemented.

## Final coordinate/input definition

Brush input unchanged. **Pen replaces absolute finger-position taps/hold** with current-camera center aiming:
- `ContentView` measures actual top/bottom HUD and right-rail global rectangles. `Brush` converts to ARView coordinates and uses `UsableCanvas` within actual ARView safe bounds. No hardcoded screen center, FOV or device size. Candidate/press capture use the same definition.
- `CenterPenProjection`: `world = currentCameraOrigin + normalizedCurrentCenterRay * penDistance`. Distance is along the current ray, **not forward-axis z**. The prior net-phone-forward term is not added in this Pen branch. Example: origin z=0, ray -Z, distance .35 → z=-.35; camera advances .20 → origin z=-.20, candidate z=-.55, still .35 from camera. No extra .20 term. Valid rotation changes ray naturally; no rotation-angle limit.
- Default .35 m. Pen drag uses the inherited **.10–8 m safety range**; its optional settings slider reflects the same value/range. Brush's existing starting-distance .15–4 m control is unchanged. Pen distance persists through release, cancellation, tool changes and lock/unlock within this session (not a new persisted preference).
- Single drag: `clamp(touchStartDistance - deltaY * .002 m/point, .10, 8)`. Up farther/down nearer. No per-frame accumulation. Clamping holds a boundary; returning into the valid range resumes from the original touch baseline. Control entry/outside-canvas cancellation stops the current gesture but **does not reset distance**. Concise boundary feedback; no main-canvas rail.
- Existing Snap can adjust the candidate to a nearby actual target; cursor displays that real snapped point. Saved anchors stay world-space fixed. At the second tap down, captured world point and closure target freeze; while holding/handling the visible marker follows that captured world position, rather than silently substituting a new center sample after camera motion. Standby center aiming resumes afterward.

## One Pen gesture state machine

`CenterPenGesture` owns first-contact depth, awaiting second tap, captured second contact, handles and cancellation:
1. First down starts depth input. Release under .25 s with maximum travel <=6 points arms a second tap; it **never commits**. A depth drag does not arm even if the finger returns to its start.
2. Second down within .32 s and44 points of first release captures the current center candidate once. Touch location is used only for gesture pairing/handle delta, never placement XY.
3. Release confirms one auto-smooth point. Second hold .30 s enters handles; motion before the hold >10 points cancels this unconfirmed creation, avoiding ambiguous rapid double-drag.
4. On hold activation, capture finger origin and camera-facing plane through the already captured anchor. Subsequent drag intersects current rays with this fixed plane and edits paired opposite handles; anchor and distance do not change. >=3 points /1 mm intentional drag becomes manual smooth; handle vector <=4 m. Invalid/parallel/out-of-range intersections retain the last valid handle. Hold with no intentional drag remains automatic.
5. One `PenCandidate` builder supplies preview and committed geometry. Creation plus handles is one history snapshot; Undo removes this creation. Automatic tangent updates skip edited manual handles. Snap closure reuses first anchor without appending a duplicate.
6. Controls (including a control touched between taps), multiple fingers, UIKit cancellation, tool/mode change, inactive/session interruption, stale/invalid tracking and viewport/orientation change clear tap pairing/unconfirmed creation; confirmed draft remains. Native window recognizer explicitly cancels pending input on controls/multifinger without relying on failed-recognizer action delivery.

Live camera translation jump protection remains separate from path length; valid rotation is not rejected by a point-distance threshold. Fresh normal pose required; no synthetic device drawing. `添加点 / Add Anchor` button provides a plain tap/VoiceOver alternative at the same center candidate. Diagnostic state/commit logs include center/distance/captured world/count/manual/closed; no per-point entity growth.

## UI / object operations

- Bottom: compact **Select, Pen, Tools**, Undo/Redo and More. Tools expands Brush, Create Shape (ellipse/rectangle/polygon), parameters. No full permanent row of modeling tools. Top keeps state/depth and Guides.
- Select/object mode with a valid object: right single column Move / Rotate / Scale / eligible Extrude / Edit Path / lock. Ineligible extrusion is not an active fake button; existing detailed geometry reasons remain available through existing APIs/properties.
- Enter transform replaces that column with Back, coordinate-space label/menu, **vertical X/Y/Z**, Free where supported, angle alternative and exact-value entry. Back changes level without confirming prior completed transform steps; operation Confirm/Cancel stays in bottom context row. No second column or transform slider.
- Axis UIControl owns its original touch and selects immediately; up/down adjusts relative increments. Left swipe >28 points with horizontal dominance locks angle-shortcut mode; vertical motion locks continuous mode. Reset current gesture to its start before shortcut preview, so no double addition. Signed0/30/45/90/180 increments, release valid target commits once, miss/cancel reverts only that gesture. Menu opens inward and clamps to actual safe window, aligned near the touched axis. Tap Angles opens a standard popover alternative. Small-height rail can scroll; native controls disable scroll touch delay/cancellation while owning a touch. Physical landscape/large-font/edge behavior remains unaccepted.
- Free Move uses existing relative screen canvas drag without axis constraint. **Free Rotate is two-axis view-relative rotation** about the operation pivot, captured camera right/up basis, no roll; it does not recenter the object. Exact rotation requires X/Y/Z. Scale has one explicit positive uniform-factor control, no undefined free-axis action. Existing pending per-gesture history and whole-operation Confirm/Cancel retained.
- Context delete explicitly deletes selected anchors or whole path objects. Segment selection retains exact-t insertion; there is **no segment-delete placeholder** and no Clear wiring. Whole-object deletion updates history, draft and helper selection; Clear remains protected in More.
- Object/Edit Path levels reuse existing data/control editing, no mesh component editor. Existing optional half-height scrollable sheets remain; closing a sheet does not confirm/cancel an operation.

## Whole-object position Pin

`BezierPath.positionPin` stores an optional **session world pivot** in editable document/history data:
- Select/object mode only, one closed object only: quiet >=.45 s hold and <=8-point travel toggles **on release** with a fresh normal camera pose. Cancellation/movement does not toggle. Pen creation never uses this branch.
- Explicit lock/unlock button and property alternative; small reusable lock label at fixed pivot. No per-node lock entities.
- Pinned object Move is blocked both canvas and axis/numeric application paths. Re-editing preset parameters cannot drag its center. Switching tools does not remove Pin.
- Rotate/scale use the stored pivot; pivot itself remains fixed when geometry is transformed. Vertices may move, intentionally. Geometry/node editing is not a promise to freeze all vertices.
- Groups containing a pinned object are explicitly unsupported for transforms; choose one object. No group constraint solver.
- Pin/unlock snapshots are Undo/Redo operations. Clear and deletion remove associated object/helper state. No camera parenting or AR-world transformation/reset.

## Preserved baseline / resource limits

Original hashes still identical:
- SmoothSurface `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`
- FillGeometry `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`
- SpatialInput (Brush math) `b1079fe200ad25b90d0f39bf196bf36abed33485a5ff8ab84c0b191100fab0ef`

Keep existing continuous Fill, parameter curves, independent Fill/Stroke/colors, segment selection/De Casteljau insertion, Snap/closure, node/object multiselect, modeling presets/extrusion/limited loft, history, bilingual preference/system fallback, volume lattice/calibration/Pin, camera/studio backgrounds, LiDAR. No default pedestal reinstated. No former gain/work-plane/streamline scheme restored.

Opacity still one normalized write before private Published assignment,80% migrated default, direct alpha/material-only updates, no per-float material cache. Recovery still same-world configuration with no unconditional resetTracking/scene recreation. Pen center branch explicitly resumes its cursor on fresh tracking rather than leaving a recovery label forever.

Limits remain:1,024 Brush samples;20k aggregate samples/generated points;128 objects;64 paths/64 nodes per path/1,024 editable nodes total;64 global/pending history steps;15 Hz plus final geometry update; model4,096 front vertices/6,144 triangles; global two-sided Fill65,536 vertices; one bounded preview; modeled outlines8,194 vertices/98,304 indices; volume1,800 logical lines/14,400 vertices; stable plane store64. New state/lock marker/control layers bounded, no every-point entities. Shared material/tube mesh algorithms retained.

## Verification evidence

Code/pure checks, **not physical gesture acceptance**:
- All nine suites pass: SpatialInput, Bezier, Fill, Surface, Modeling, State, Usability, AxisCalibration, PenLattice.
- New checks: first tap no commit, second one commit, relative depth nonaccumulation/boundary return, handles never depth, cancellation clears pairing, actual-HUD usable rectangle, current-ray translation counted once/90° rotation allowed/nonfinite rejection, preview=commit/manual preservation, Pin policy and fixed pivot under rotation/scale; left-swipe locking/menu bounds. Existing concave/nonplanar/cap/loft/resource regressions pass.
- One intermediate test run was interrupted by a concurrent source edit; affected Usability/AxisCalibration suites were rerun successfully after edits. No failed intermediate run counted as a pass. A same-ID copied fixture was corrected to use two genuinely distinct objects for the group-Pin test.
- Existing-project signed Release build, codesign and exact compiled English/zh-Hans catalog checks are required before final installation. Source catalog now400 bilingual entries. Final build/deployment result appended below.

Pure suites use the previous commands, including `PenGesture.swift` and `VolumeLattice.swift` in geometry inputs. They cannot validate native recognizer timing, hand feel, optical surface/axis layout or phone movements.

## Physical tests — next, one group at a time

No new user acceptance yet. Start only group1 after installation:
1. Select Pen, ensure normal tracking (calibration may be explicitly skipped). Aim center at empty space. Single upward/downward drag: distance changes and stays after release, **zero anchors**. One single tap: zero anchors. Double tap: exactly one point at captured center candidate. Turn/move phone and repeat; saved point must stay world-fixed. Report count/location/depth behavior before proceeding.
2. Double tap second hold, wait briefly then drag: fixed anchor, handles change, distance unchanged; release and Undo once removes that entire new point. Hold-no-drag auto; control/multifinger/cancel/lock recovery no duplicate/no lost prior nodes.
3. Selected object Rotate: vertical axes, up/down, left signed angles, tap Angles, miss/cancel, per-gesture Undo and overall Cancel/Confirm; Free Rotate view axes/no roll. Narrow/landscape/dynamic type/hand and scroll ownership need real testing.
4. One closed object: long hold then release locks; canceled hold does not; Move/precise Move blocked, rotate/scale fixed pivot, unlock and Undo/Redo. Tools/phone move/lock/unlock must not alter confirmed objects.
5. Brush immediate first sample/input, path insertion, modeling, opacity0–100, lattice, Fill/Stroke, language, background/LiDAR and recovery regression.

## Still future / not implemented

No segment breaking/deletion topology, mesh vertex/edge/face editing, surface interior points, sculpt/push-pull, RoomPlan, hardware or sharing. Selecting an object still selects; direct drag requires explicit Move mode. Object Pin has no cross-session persistence. Free rotation is view two-axis only, not arcball/roll.

## Final build / device deployment (2026-11-17)

- Final existing-project Release build succeeded (`/tmp/ARBrush-center-pin-build.log`); deep/strict codesign passed. Final source/executable manifest `/tmp/ARBrushBuild/verified-center-pin-2026-11-17.json` rechecked after the interrupted tool session: **zero mismatches**. No Swift/catalog edits after final build.
- Compiled en/zh-Hans strings exactly match all400 catalog entries. Surface and Brush math baseline hashes above unchanged.
- Final in-place installation completed after **17:34:33 EST**, bundle `com.ruoyu50.ARBrush`, paired iPhone13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`; installation URL ends `7C554B38-7D09-4486-940A-5ADE858BB551/ARBrush.app`. A preceding intermediate install was superseded by this final UI build. No uninstall/data erase.
- Launch succeeded **17:34:45 EST**, PID5101, diagnostics1 and self-check0. Console `/tmp/ARBrush-center-pin-console-2026-11-17.log`, initial console session4050. Agent-server recovery lost that host console session (`Unknown process id4050`), but supported device process inventory confirmed the **same PID5101** and final installation path still running. Do not restart just to reconnect console.
- Diagnostics remain enabled in the app and persist bounded actual-input `Library/Caches/ARBrushDrawingCheck/trace.txt`, retrievable with devicectl after user feedback even without host console. No synthetic sampling enabled.
- Startup screenshot copied and visually inspected: `/tmp/ARBrush-center-pin-startup-2026-11-17.png`. Top status and bottom calibration/tool controls visible without overlap in captured portrait viewport375×812. It shows a dark camera and **waiting for fresh normal tracking**. No normal-pose, restored-cursor, Pen/axis/Pin gesture pass can be inferred. Right rail needs a selected object and has not been optically verified. If camera remains dark while actually pointed at a lit room, treat that as a reported issue before testing new gestures.
- Next user action: bring app foreground, point at a lit textured room, slowly scan until normal cursor appears; may explicitly skip reference calibration. Then group1 only (Pen depth / single tap / double tap). Wait for actual user feedback before handle/transform/Pin groups.
