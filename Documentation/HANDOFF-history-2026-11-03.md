# ARBrush handoff

## CURRENT: unrestricted rotation + editable 3D Bezier MVP (2026-11-03)

This section supersedes all earlier scope/acceptance gates below. User explicitly authorized pen creation/editing this round, removed angle limits and forbade reintroducing angle limits through mapped-point jump thresholds. Actual negative feedback remains about the abandoned gain/plane/snap/streamline scheme. **There is no physical acceptance feedback for this new version yet.**

### Implemented and actual coordinate contract

- Existing project continued. No git/gh, repository operations, uninstall/data erase, publishing, external hardware, shape tools, surfaces or faces. Gains, grids, work planes, snapping and streamline remain absent.
- First completed the revised brush input and built it separately; then added pen creation/finish/close; then selection/editing and history. Final integrated signed Release build succeeded at 18:28:35. Source/executable SHA-256 inventory: `/tmp/ARBrushBuild/verified-pen-mvp-2026-11-03.json`.
- Removed quaternion/20-degree angle gate **and** solved-tip >25 cm jump gate. The old fixed-axis ray/section intersection was also removed: that construction became singular near side-on views and would impose an indirect angular restriction. No ray-vs-initial-axis cosine cutoff remains.
- Current model: freeze initial camera origin `C0`, forward `f0`, initial radial distance `d0`. Signed forward input `s=dot(C-C0,f0)`; nominal input coordinate `d0+s` (safety 0.10–6 m). Current world tip is `P=C + ray(screenXY)*d0`, with ray derived from current ARKit view/projection, effective interface orientation and actual ARView viewport. The current camera origin already contains the one signed forward translation; adding `s` again to ray distance would double-count it. Thus centered/aligned forward 0.20 m changes tip world position 0.20 m while camera distance remains d0. Returning camera position returns the same tip for the same orientation/screen target. Rotation alone changes the ray, not `s` or d0.
- This is **radial camera distance**, not a fixed camera-Z/work-plane depth. Moving finger off-center keeps radial distance d0; world-axis projection can change. At arbitrary rotation the nominal input coordinate d0+s is **not** `dot(P-C0,f0)`; do not call it world axial depth. UI displays signed forward net movement and current camera distance while held; diagnostics use `inputDepth`, not the old `worldDepth` label.
- Free rotation changes current tip world position to prioritize controlled screen position, including large legitimate world moves. No existing sampled point or completed path is transformed. Raw *camera-origin* translation discontinuity >25 cm/sample remains a separate tracking safeguard; normal-tracking/fresh-pose (0.25 s), finite-coordinate, distance/viewport, cancellation, lifecycle and budget safeguards remain. There is no mapped-path-length cutoff.
- Initial radial distance defaults to 0.35 m and setting supports 0.15–4 m for new brush strokes/new pen paths. Existing candidate/selected point gestures start at that point's actual camera distance to avoid jumping. Distance safety is 0.10–8 m. Existing objects never move when settings change.
- Interface rotation/viewport changes no longer explicitly end the stroke: gesture bases and relative offsets are converted through UIScreen fixed coordinate space into current ARView coordinates; current UITouch location is refreshed during AR sampling. Native UIKit cancellation can still end a gesture. This coordinate-conversion behavior still needs physical portrait/landscape testing.

### Brush, pen and select behavior

- **画笔:** blank single touch starts at center immediately using current usable pose; relative finger displacement is 1:1 UIKit points. Release finalizes last valid endpoint and resets idle cursor to center. A 2 mm distance deadband only filters later points, with no time smoothing. Existing tube/material/throttle/pedestal/LiDAR behavior retained.
- **钢笔:** idle first cursor is center. Hold + relative drag/phone depth moves a yellow candidate; release confirms exactly one world anchor. First confirmation creates the first formal point. Unconfirmed candidate uses one reusable yellow mesh for only the final segment, and never enters formal data/history. Each new touch starts from the previous candidate's projected screen location/radial distance, with no down-jump or forced recenter. If it is offscreen, prompt to move phone until visible rather than silently relocate it.
- Explicit **结束路径**, **闭合路径** (minimum three anchors, connects only, no face), **取消草稿**. Finish/close retain editable world data. Cancel draft explicitly removes the current draft and is undoable. Tool switches cancel the current unconfirmed gesture, retain all confirmed nodes including the draft, and clear candidate preview. Returning to pen resumes the confirmed draft.
- **选择:** tap a path/anchor/handle to select; then drag that item or use blank canvas below it for relative editing with the same phone-depth model. This tool never creates brush geometry or new anchors. Tap selection alone has no data/history mutation. Editing starts after 3 screen points or 5 mm signed forward travel, updates at most 15 Hz, and applies a final sample on release. Touch cancel/multitouch/app interruption/tool switch rolls back the whole uncommitted drag to its start document.
- Anchor selection translates its incoming/outgoing handles together. Handle editing changes the explicit world control point. Corner/smooth toggle; smooth reflects the opposite direction while preserving its own length, with no enforced symmetry. Explicitly edited open-end handles are retained when appending/closing. Open first incoming/last outgoing handles are stored/editable but affect geometry only after closure/continuation, explained in UI. Delete handles by deleting their anchor; deleting below three nodes reopens a closed path; deleting its final node removes the path/draft reference.
- Hit regions: 24 screen points for anchors/handles/curve, selected-node handles separately selectable via the “锚点/入柄/出柄” picker even if collapsed. White anchors, cyan handle lines/squares, green selected marker, yellow unconfirmed candidate. Auxiliary markers are three reusable 2D shape layers, no entity per point.

### Data, geometry, history and resources

- `BezierPath.swift`: value data for world anchor, incoming/outgoing handles, corner/smooth flag and explicit-handle flags, open/closed/finished states, color and stable path ID. Defaults put handles at one-third chord for straight new segments unless the user explicitly edited the unused endpoint handle or chose smooth continuation.
- Adaptive De Casteljau aims at 2 mm world-space control-polygon-to-chord error; recursion depth <=10 and <=1,024 sampled points/path. Reject overflow/invalid coordinates rather than dropping segments or silently violating the target. Display samples are derived; editable nodes are retained independently.
- Up to 64 pen paths, 64 anchors/path, 1,024 total editable anchors; combined live brush + pen object cap 128, sampled-point cap 20,000, with preview points reserved in scene budget. One cached-color tube/model per path, one reusable preview mesh/model under a world-origin anchor, no infinite point entities. Unchanged paths do not regenerate meshes. Edits/previews render at most 15 Hz, final release forces synchronization.
- Global Undo/Redo covers brush strokes and pen add-anchor, full drag, corner/smooth change, delete-point, finish, close and explicit cancel-draft. Retains most recent 64 operations. One full drag produces at most one history entry, not per-frame entries. New committed changes invalidate Redo. Pen snapshots are bounded value data; Undo drops path meshes/auxiliary display as needed. Brush Undo immediately frees the GPU mesh, retaining only bounded sample data/material for reconstruction on Redo.
- Clear cancels live work, releases active and redo brush resources, clears document, history, candidate/selection and derived path models/preview/markers; leaves pedestal and LiDAR/session references. Material reuse remains. Brush cap 1,024 points/stroke, total 20,000 and 15 Hz mesh updates retained. Data remains in memory only, with **no disk drawing save/load/export**.

### Verification evidence and device state

- Automated `SpatialInputChecks.swift` passed: relative XY/reprojection, signed forward/return/no double-add, viewport shapes, static world sample values, no angle restrictions at >90/180/multiple rotations, near-parallel ray allowed, finite/distance/raw-camera guards, first point/deadband, endpoint/point/mesh limits. Mathematical checks only, not touch/ARKit physical acceptance.
- Automated `BezierChecks.swift` passed: default straight and 3D cubic data/tessellation; anchor translates handles; unequal smooth handle lengths; explicit endpoint handle survives append; closure/deletion; immutable value snapshots used for rollback/history; node/tessellation caps and nonfinite rejection. The complete UIKit Undo/Redo/cancel flow is **not** proven by these pure tests.
- Signed final Release build and local codesign verification passed. Only final build warning is skipped AppIntents metadata extraction (no dependency).
- **In-place installation succeeded 18:28:55; app launched successfully 18:29:04** on paired iPhone 13 Pro Max. Previous FBS Security failure did not recur. No app-data erase/uninstall. Diagnostics=1 and synthetic self-check=0. Active console session ID `75933`; file `/tmp/ARBrush-pen-mvp-console-2026-11-03.log`. Do not relaunch during user testing (drawings remain in memory).
- Startup logs confirm scene-update subscription and UI snapshot, not touch acceptance. Retrieved startup screenshot `/tmp/ARBrush-pen-startup.png`: brush controls/tool picker visible within safe area without overlap. Pen/select panels, actual cursor timing and interaction remain unverified.

Run checks:

```sh
swiftc ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
swiftc ARBrush/SpatialInput.swift ARBrush/BezierPath.swift Tests/BezierChecks.swift -o /tmp/ARBrushBezierChecks
/tmp/ARBrushBezierChecks
```

### Actual touch evidence received after launch (same session)

While preparing handoff, the live non-synthetic console received real user operations. Log review found multiple brush `Press-time sample: stroke=true, points=1` events and release/finalization, a distance-setting end event, pen tool switches with confirmed content retained, at least six `新增锚点` commits and a `闭合路径` commit. A pen candidate crossing viewport bounds ended with `笔尖到达屏幕边界，请重新落笔` before confirming that candidate. This establishes actual input delivery and commit/cancel events, **not rendered-first-point timing or subjective usability acceptance**. No new textual user feedback yet, and select/handle editing, free-rotation feel, global history, cancel/multitouch/lifecycle and sustained-resource acceptance are still pending. Keep the running console/app; do not reinstall/relaunch over the user's current in-memory drawing.

### Physical acceptance: await feedback, test one group at a time

1. **First group now: brush.** Keep tool 画笔 and depth 0.35 m. Scan until cursor appears; phone still, press below center (immediate center dot); drag finger right/up slightly; release (cursor center, old stroke stays). Tap color/depth controls without drawing. Record exact first-point/down-jump/release/control result and compare real `INPUT` logs. Do not mark passed before user feedback.
2. Brush forward 20 cm/return, then rotate >20 degrees/side-on/180 while holding in a safe stationary location: no explicit angle stop or mapped-tip-length stop; cursor remains controlled, forward net remains near zero for rotation about camera center. Real hand pivots include actual camera translation, which may yield nonzero signed input. Check viewport rotation separately. Track/cancel/multitouch/background protections must still stop, no automatic continuation.
3. Pen only after brush results: first tap confirmation, second hold-preview-release, third anchor, no jump on re-touch; finish/close/cancel-draft. Switch tools mid-preview; confirmed draft survives and preview disappears. Check 3D forward/back input and free rotation separately for candidates.
4. Select only after creation results: select path/anchor/each handle; tap without edit; move anchor/handles with finger and phone depth; unequal smooth lengths; unused open-end/closed seam behavior; delete endpoints/interior; cancel a drag via second finger or controls and verify whole drag rollback. Confirm one Undo/Redo per drag, add/delete/finish/close, mixed brush/pen history and Clear cleanup. Compare actual HISTORY/PEN/INPUT logs.
5. Long-session memory/FPS, near/far cursor and hit targets, resource-limit messages, LiDAR on/off, iPad/landscape/dynamic-type layouts remain unverified. If an interaction fails, fix it and retest before expanding scope. No surfaces/shapes/external input in this round.

---

## Historical sections below — superseded by CURRENT above

## Active experiment: relative screen XY + signed phone depth (2026-11-03)

**Latest actual user feedback:** the fixed-direction + fine/spatial gains + work-plane/snap/streamline experience was poor; user explicitly abandoned that scheme. It is no longer the active design. Do not resume it or begin pen/surface tools.

### Recovery and scope

No reliable pre-experiment source backup was found among the local project/known temporary files. Stable rendering/resource behavior was restored manually from current code and historical handoff, **not an exact historical rollback**. Before editing, copied the superseded experiment sources/tests/handoff to `/tmp/ARBrush-before-screen-input-20261103/` (temporary local backup; not a historical stable version). No git/gh, no unknown-file deletion, no project recreation.

Removed the previous gains, fine/spatial modes, locked work planes, grid entities, endpoint snap metadata/logic and streamline filter from active code/UI. `SpatialInput.swift` now contains only the new screen/depth model and safety helpers. `HoldDrawButton.swift` is retained as an unused known legacy source; there is no toolbar drawing shortcut or second input mode in the new UI.

Preserved capped tube/model per stroke, cached color materials, 4 mm tube radius, immediate first-dot sphere, world-origin anchors with world-space vertices, colors, Undo/Clear resource release, pedestal, optional LiDAR reconstruction/occlusion. Limits remain 1,024 points/stroke, 20,000 total points and 128 strokes; active mesh rebuilds at most 15 Hz and one final rebuild. Drawing is in-memory only; no disk persistence or save/export was added.

### Precise current input definition

- Actual ARView bounds/coordinates are used. Idle cursor is at viewport center. Touch-down anywhere in blank AR canvas starts there, **not at finger location**. Subsequent target = center + currentTouch − initialTouch (UIKit screen points, 1:1, no gain modes).
- Each stroke records initial AR camera position `C0`, forward `f0 = -camera.z`, orientation quaternion and depth `d0`. Initial depth defaults to 0.35 m, adjustable 0.15–4 m. Settings never transform existing geometry.
- Signed net forward translation `s = dot(C - C0, f0)`; target world axial depth `D = d0 + s`. Neither lateral translation nor rotation is used as depth input. There is no cumulative travel integral.
- Current ARFrame camera `viewMatrix(for:)` and `projectionMatrix(for:viewportSize:zNear:zFar:)`, with window-scene effective interface orientation and actual ARView viewport, generate a world ray for the controlled screen point. Inverse projection and view rotation are applied separately to avoid world-position subtraction precision loss. No hardcoded viewport or FOV.
- Intersect current ray `P = C + t*r` with `dot(P-C0, f0)=D` using `t = (D - dot(C-C0,f0)) / dot(r,f0)`. This is an invisible mathematical depth section only; **not a revived work-plane/grid feature**.
- Numeric example with forward positive: initially camera depth 0, tip depth 0.35. Camera advances 0.20: `D=0.55`, ray travel stays 0.35, world tip advances 0.20, not 0.40 or 0.00. Camera returns to 0: `D=0.35`. At off-center screen locations or after slight rotation, ray distance differs from axial world depth; UI labels both separately.
- Screen XY is the primary constraint, so light lateral motion/rotation changes the current tip's world coordinates as necessary. Only newly sampled points receive that compensation; completed and already-recorded stroke vertices/anchors are never transformed. No fake stabilized camera/world transform.
- White world dot and a 16-point ring projected from the solved world point identify the true tip; the ring remains visible at long distances without adding entities per sample. Release finalizes the actual final touch target and returns the idle cursor to center; saved geometry stays in world space.

### Input lifecycle and safety

`CanvasTouchHost` observes its window with a simultaneous, non-cancelling UIKit recognizer. It starts only from a direct single touch hit-tested into ARView; controls/panel shields do not start drawing. Receiving all window touches allows a second finger on controls to cancel a canvas stroke. Dragging into controls/outside canvas, UIKit cancellation, multi-touch, screen orientation/size change, app inactive/backgrounding and AR interruption end the current stroke; remaining/moved touches cannot automatically restart it.

Touch-down reads the latest **normal tracking** pose (freshness <=0.25 s). Unlike the older stable version, limited tracking now ends/rejects input rather than accepting uncertain positions. A fresh touch is required after loss of usable pose. Large rotation (>20 degrees from down, including roll) ends with a prompt. Raw camera position jump >25 cm/sample or solved-tip jump >25 cm/sample ends before recording the discontinuity. These are initial safety values requiring physical tuning, not claims of optimal feel.

Safety bounds: initial depth 0.15–4 m; signed world axial depth from C0 during a stroke 0.10–6 m; solved camera-to-tip distance 0.10–8 m. Rays pointing behind/nearly parallel to the depth section, nonfinite values or screen target outside viewport are rejected. Crossing a boundary ends with a prompt rather than extending/clamping a hidden path.

Only a 2 mm world-space distance deadband applies after the immediate first point. No temporal smoothing, chasing animation or streamline filter. Final valid endpoint is retained immediately within resource limits. Verify compensation jitter/point consumption physically before changing deadband; do not reintroduce visible lag.

### Automated evidence and device status

`Tests/SpatialInputChecks.swift` now tests A–E **mathematically only**: finger relative XY with no down-jump; reprojection in multiple viewport shapes; light lateral/yaw/roll screen compensation without depth input; +20 cm forward produces world +20 cm and camera distance 0.35; return and backward signs; unchanged stored world points. Also rotated initial forward, rotation/raw-jump/nonfinite/near/far safety, 2 mm deadband, endpoint preservation, stroke cap and mesh indices/normals/vertex bounds. These do not test UIKit delivery, ARKit projection on-device, rendered timing, jitter, resources over a long session or actual hand feel.

```sh
swiftc ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
```

Signed Release build succeeded after refreshing the missing automatic development profile with `-allowProvisioningUpdates`. Final install/launch status is appended below. No uninstall/data erase. All physical acceptance remains pending for this new input model.

### Final build/install/launch result for this experiment

- Final current-code signed Release build: **succeeded** (18:07:09). `codesign --verify --deep --strict` passed; every app Swift source/project file predates the final executable. SHA-256 inventory: `/tmp/ARBrushBuild/verified-screen-input-2026-11-03.json`. Math/resource executable passed after the latest test additions. Remaining build warning only AppIntents metadata extraction skipped (no dependency).
- **In-place install succeeded** at 18:08:34 on the paired iPhone 13 Pro Max. No uninstall, app-data erase or project recreation.
- Launch at 18:08:46 **failed**: CoreDevice 10002, FBSOpenApplicationServiceErrorDomain 1 / FBSOpenApplicationErrorDomain 3, `Security`: invalid signature, inadequate entitlements or developer profile not explicitly trusted (the device error lists alternatives; it does not prove which one).
- Checked locally: refreshed profile is currently valid (2026-11-03 23:04:46 UTC through 2026-11-10 23:04:46 UTC); app/profile application identifier, team identifier and `get-task-allow` match; codesign validation passed. These checks cannot establish device-side developer trust.
- User asked to check Settings → General → VPN & Device Management → ARBrush developer app, trust/verify if available, and report exact device text if already trusted or verification fails. No rebuild/reinstall loop.
- Attempted console file `/tmp/ARBrush-screen-input-console-2026-11-03.log` currently contains the launch failure only; **there is no running new-model touch-log session yet**. Start a new console session with diagnostics=1/self-check=0 after device trust is resolved. Do not claim actual new-model touches recorded or physical interaction passed.

### Actual-touch diagnostics and grouped acceptance

Launch with `ARBRUSH_DRAWING_DIAGNOSTICS=1`, `ARBRUSH_DRAWING_SELF_CHECK=0`. Live logs include actual down/release/cancel reason, touch coordinates, viewport, press-time first sample, 4 Hz screen target/net-forward/world-depth/camera-distance/world-point/sample-count, final world endpoint, limits and mesh finalization. The bounded (200-line) device cache trace includes monotonic timestamps at `Library/Caches/ARBrushDrawingCheck/trace.txt`; it is a diagnostic cache, **not saved drawing data**. Keep the console capture for the full session. Do not relaunch between test groups because drawings are in memory.

Guide one short group, await user feedback, compare logs, fix issues before advancing:

1. Phone still: press below center, immediate center first point; drag right/up ~30 screen points, same direction with no initial jump; release returns cursor to center, old stroke stays. Controls must not add geometry.
2. Finger stationary: slight lateral/vertical phone moves and <20-degree yaw/roll keep active cursor screen XY; then forward ~20 cm/back to origin changes only the net world axial depth as defined. Check display world 0.35→0.55→0.35, camera distance ~0.35 for centered aligned movement. Some world compensation of current tip during light rotation is intended.
3. Drag into controls, second finger on canvas AND on controls, OS cancellation, background/resume, orientation change, tracking loss and >20-degree rotation: ends with no auto-resume or long connecting segment. Test in a clear space; do not force fast unsafe phone movement to provoke jumps.
4. Release then walk/rotate; previous strokes remain world-anchored. Change initial depth 0.15↔4 m, color and LiDAR; no existing-path deformation. Undo/Clear release only drawing resources; pedestal/LiDAR remain. Check stationary-hold jitter/point growth, sustained memory/FPS and readable limit messages.

User feedback so far concerns only the abandoned version. No new model touch/feel pass is claimed. No external input hardware, Bezier/control-point editor, shapes, grids/snaps or surfaces implemented.

---

## Superseded history below — not the active input model

Updated 2026-11-03. Continue the existing project; do not rebuild the project structure.

## Current iteration: spatial-input foundation (awaiting physical acceptance)

**Evidence distinction:** user feedback “drawing works well” describes the previous version. This iteration has automated math/resource checks and a signed build; actual touch, cancellation, phone movement, occlusion and visual usability have not yet been physically verified. Do not call synthetic input a touch test. Do not proceed to the pen MVP until this foundation passes physical acceptance.

### Implemented

- Blank AR canvas press begins immediately using the latest usable pose; release/cancel ends. A native `CanvasHoldGesture` is attached only to ARView, so controls do not start strokes. Movement re-hit-tests the window and cancels when the touch leaves the AR surface or enters an overlay. Panels include a background input shield. App inactivity/backgrounding and AR interruption still end drawing and pause appropriately.
- Large permanent Hold to Draw button removed. Compact “绘制” shortcut supports hold/release, drag-out and cancellation; VoiceOver activation toggles a continuous stroke on/off. Its physical behavior is pending validation.
- Default tip distance remains 0.35 m; range is 0.15–4 m. Distance controls initial placement only, never existing strokes.
- Default fine mode: all three translation axes 0.25× (adjustable 0.1–1). Spatial mode: lateral/vertical `clamp(distance / 1 m, 1, 8)` times an adjustable multiplier (0.5–2, default 1); depth stays 1×. These are initial tuning parameters, not a validated best feel.
- Each stroke freezes camera origin/orientation, distance and gains on its first usable pose. Mapping: `world = origin + basis * ([0,0,-distance] + gains * transpose(basis) * cameraTranslation)`. Idle rotation aims; during the stroke rotation changes the view only, with no additional tip sweep. All retained geometry remains world-space.
- Raw camera positions are checked for nonfinite data and >25 cm per-sample tracking discontinuity **before gain**. Mapped path length is no longer subjected to that threshold. Fine sampling uses 1 mm instead of 5 mm. First sample bypasses spacing and mesh throttling.
- Horizontal, vertical and current-view work planes can be placed/replaced and locked, or removed. Existing objects never move. Projection constrains new points. Reference grid is one finite mesh, 42 lines / 168 vertices, 2 m square, 10 cm spacing; units appear in the interface. Grid constraints are independent from LiDAR physical occlusion.
- Grid intersections within the displayed grid and completed-stroke endpoints support snapping with cursor/status preview. Tolerance is 18 screen points plus a 25 cm world cap; endpoints must be coplanar when a plane is locked. There are no pen control points yet, so **control-point snapping is pending**, not claimed implemented.
- The white spatial cursor is updated from the exact point supplied to the path sampler after mapping, smoothing, plane constraint and snapping, including during drawing.
- Streamline strength 0–100%, default off. Causal exponential filtering has up to 80 ms time constant; stronger means more lag. First sample is immediate. Release retains the final constrained target synchronously and rebuilds once; there is no post-release animation/queue. Maximum endpoint append respects both stroke and global point budgets.
- Preserved cached materials, a capped tube mesh/model per stroke, 15 Hz mesh rebuild throttle, immediate first sphere, 1,024 points/stroke, 20,000 total points and 128 strokes, resource release in Undo/Clear, pedestal and LiDAR toggle. Undo/Clear also release stored endpoint metadata. Work plane is a separate reference and remains until explicitly removed.
- Drawings remain in memory only; no disk persistence, save/load or export.

### Code and checks

- `SpatialInput.swift`: pure mapping, plane math, causal filter, raw tracking guard.
- `ARViewContainer.swift`: native canvas gesture lifecycle and overlay hit-test cancellation.
- `Brush.swift`: shared final cursor/sample pipeline, bounded plane grid and snapping, endpoint completion.
- `ContentView.swift`, `HoldDrawButton.swift`: compact controls, settings, accessibility shortcut.
- `Tests/SpatialInputChecks.swift`: executable assertions for 20 cm → 5 cm fine xyz, 4 m spatial 20 cm → 80 cm xy / 20 cm depth, translated/rotated local frames, plane/grid projection, filter first sample/off/convergence/no overshoot, raw jump guard, amplified-path acceptance, fine spacing, finite rejection, final endpoint and point cap, mesh vertex/index/normal bounds.

Run checks from the project root:

```sh
swiftc ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
```

Final signed Release build succeeded using `/tmp/ARBrushBuild`. Automated checks passed, including mesh bounds. Only build warning: AppIntents metadata extraction skipped (no AppIntents dependency).

In-place install was attempted on the paired iPhone 13 Pro Max. It failed **before installation** because the developer disk image could not mount: `kAMDMobileImageMounterDeviceLocked` (CoreDevice 12040). User was asked to unlock and keep the phone awake. New version is not yet installed/launched. No uninstall or data erase was performed. The optional legacy drawing self-check remains opt-in; leave it off for physical acceptance.

### Physical acceptance session: 2026-11-03 follow-up

- Read this handoff and actual input/mapping/rendering code again. No source changes and no rebuild in this follow-up.
- Confirmed all current Swift files and project configuration predate the existing successful signed Release executable (16:46:00; latest source 16:45:50). `codesign --verify --deep --strict` passed. Source/executable SHA-256 inventory saved at `/tmp/ARBrushBuild/verified-inputs-2026-11-03.json` for subsequent comparisons.
- At 16:52:23, one in-place installation attempt failed before install: CoreDevice 12040, MobileImageMounter `0xe80000e2`, `kAMDMobileImageMounterDeviceLocked`. Device remained locked, so no repeated rebuild/install loop and no launch attempt of an uninstalled version. No app-data erase or uninstall.
- Waiting for user to unlock the connected phone and keep it awake. No new user interaction feedback, actual touch logs or physical acceptance results yet. All acceptance items remain pending.
- After successful install, launch with `ARBRUSH_DRAWING_DIAGNOSTICS=1`, `ARBRUSH_DRAWING_SELF_CHECK=0` and console logging. Pull `Library/Caches/ARBrushDrawingCheck/trace.txt` from the app data container after each short test batch. Current logs record real begin/end, synchronous first sample, geometry finalization, tracking feedback and stop reasons; they do not yet log per-axis motion measurements or distinguish native cancel from release. Add targeted instrumentation only if needed to diagnose observed issues, rebuilding only for actual changes.
- Guide in short batches: (1) stationary press/release and controls; (2) drag-out/cancel/background/resume; (3) fine/spatial gains and rotation with plane/snap/streamline off; (4) locked planes/snap/streamline endpoints; (5) existing-stroke invariance, 0.15–4 m range, LiDAR and Undo/Clear. Record user observations separately from log evidence. No pen/surface work in this session.

### Unlocked-device follow-up: installed and awaiting first user test

- User confirmed device unlocked. At 17:06:56, source/project/executable SHA-256 values matched the verified build inventory; no rebuild needed. In-place installation succeeded (bundle `com.ruoyu50.ARBrush`); no uninstall or app-data erase.
- At 17:07:04, app launched successfully with `ARBRUSH_DRAWING_DIAGNOSTICS=1` and `ARBRUSH_DRAWING_SELF_CHECK=0`. Console confirms scene-update subscription and interface snapshot. This is startup evidence only, not touch acceptance.
- Live console session ID: `67901`. Console output: `/tmp/ARBrush-touch-console-2026-11-03.log`. Device cache trace: `Library/Caches/ARBrushDrawingCheck/trace.txt`. Avoid relaunching during the test because drawings are in-memory.
- Per user instruction, guide ONLY first batch: stationary canvas press produces immediate dot, release ends, controls do not draw. Await user feedback before any later batch. No actual touch feedback or acceptance outcome yet.

### Required physical acceptance before pen MVP

1. Stationary blank-canvas press: first point appears immediately; release retains it. Canvas movement does not use finger coordinates to position the stroke.
2. Cancel/drag into top/bottom panels, sliders, toolbar and app inactive/background/AR interruption: stroke ends without reconnecting on re-entry. Controls and panel blank areas never start drawing. Test compact shortcut and VoiceOver start/stop.
3. With plane/snap/streamline off: fine mode 20 cm phone movement gives about 5 cm in x/y/depth; spatial 4 m placement gives about 80 cm xy and 20 cm depth. Rotation in place must not sweep a stroke. Releasing and rotating must aim the next point. Existing strokes stay fixed after settings changes.
4. Each plane orientation stays world-locked; visible units and grid size are readable. Cursor matches actual deposited geometry and snap status. Test grid and coplanar endpoint snap at near/far distances.
5. Streamline 0 and high strength in both modes: immediate first point, acceptable lag, final endpoint retained immediately, no long chase after release. Check long sessions with LiDAR off/on, memory and FPS.
6. If any base interaction fails, fix it before adding the pen. Actual control-point editing cannot be checked yet because it is deliberately not implemented before this gate.

### Next stage design only (not implemented)

- Pen MVP after acceptance: retain a plane-local cubic Bezier model independently from display tessellation; confirm the spatial cursor to append anchors; select/move anchors and incoming/outgoing handles; corner/smooth modes; explicit finish/close/cancel/delete-draft semantics. Use bounded tessellation and object/point budgets. Command snapshots cover point creation and control edits with Undo/Redo; global Undo/Clear must release path meshes and all handles. Include handle snap targets with screen-based tolerance and exclude editing handles from canvas drawing input.
- Later only: straight line/rectangle/circle/ellipse tools; coplanar closed-profile face generation with self-intersection/degeneracy checks; surface control points and nonplanar surfaces; external controllers/stylus/natural spatial input. No implementation of these in this iteration.
- No git/gh, repository initialization, commits, pushes, publishing, uninstall or app-data erase.

---

## Historical handoff (2026-10-14; describes the prior stable build)


Updated 2026-10-14. Latest user feedback: **drawing now works well**.

## Current app and changes

Hold **Draw** and move the phone to create colored, world-anchored 3D strokes. Features: five colors, Undo, Clear, automatic horizontal-plane pedestal placement, and optional LiDAR reconstruction/occlusion. Unsupported devices have a disabled LiDAR control.

Tools/frameworks: Swift, SwiftUI, UIKit, ARKit, RealityKit (`ARView`, `MeshDescriptor`), Combine, simd, OSLog; Xcode, `xcodebuild`, `xcrun devicectl`. Deployment target: iOS 26.5.

Changes verified against current code:

- Jetsam reports confirmed memory-limit (`highwater`) kills near 3 GiB. Original code created unlimited entities per dot; individual allocation causes were not proven.
- One eight-sided capped tube mesh/model per stroke, radius 4 mm; active rebuilds at most 15 Hz, finalization on stroke end, cached color materials, resource release on Undo/Clear.
- Filter points closer than 5 mm **after the first sample**. Limits: 1,024 points/stroke, 20,000 total points, 128 strokes. Limits show messages without deleting existing strokes. A sample jump over 25 cm ends the stroke. No mesh chunks.
- Fixed mixed coordinate spaces: samples/vertices use AR world coordinates under world-origin anchors; saved strokes stay fixed as phone position or tip distance changes.
- Native hold-to-draw button replaces camera-view gestures. Release, drag-out, cancellation, app inactivity/backgrounding and AR interruption end drawing. Other controls cannot initiate drawing.
- Touch-down samples the latest usable camera pose immediately (freshness threshold 0.5 s) and creates a sphere without waiting for filtering, throttling or two tube points. Unusable poses show feedback and retry while held; limited tracking is allowed with feedback. Previously, touch only set a flag and sampling awaited a scene update; the full cause of the perceived movement delay remains unproven.
- Default tip distance: **35 cm**. Slider: **15–80 cm**, 1 cm steps, centimeter display. Distance changes end the active stroke. Separate white 2 mm-radius preview follows the tip while idle and hides during drawing; Undo/Clear do not treat it as a stroke.
- LiDAR toggle disables reconstruction and occlusion processing; mesh debug visualization is off. Session pauses while inactive.

## Validation and open checks

**User feedback:** drawing works again and now works well; this is manual feedback, not an automated result.

**Tool checks:** signed Release builds, in-place device installs and final launch succeeded. Sampling/mesh checks passed for translated coordinates, spacing, invalid inputs, maximum length, indices, winding and finite normals. Earlier synthetic device snapshots showed the first dot, active tube and retained/finalized tube; Undo removed the test stroke. Final interface capture showed controls above the safe area without overlap.

**Still unverified by automation:** actual stationary-press timing, cancellation/interruption, distance changes, preview visibility, control isolation and sustained memory/FPS with LiDAR on/off. Physical-device UI testing timed out enabling automation before gestures; temporary test-target configuration was removed. Synthetic samples do not validate touch input. Long-session evidence is still needed before declaring the original crash resolved.

Earlier `NSInvalidArgumentException` came from a `devicectl` process filter, not ARBrush. The separate locked-device launch error was explicit.

## Source and limitations

- `ARBrush/Brush.swift`: session, sampling, first dot, preview, stroke resources, limits, LiDAR and diagnostics.
- `ARBrush/StrokePath.swift`, `StrokeMesh.swift`: bounded world-space points and tube geometry.
- `ARBrush/HoldDrawButton.swift`: native input/cancellation.
- `ARBrush/ContentView.swift`: controls, distance slider, safe areas and app lifecycle.
- `ARBrush/ARViewContainer.swift`, `ARBrushApp.swift`: hosting/entry; `ARBrush/pedestal.usdz`: model.

Drawings are in-memory only; no save/load/export. Limited tracking can reduce accuracy. `README.md` describes the old gesture/dot implementation; prefer current code and this handoff.

Optional launch variables: `ARBRUSH_DRAWING_DIAGNOSTICS=1` records cached traces/snapshots; `ARBRUSH_DRAWING_SELF_CHECK=1` runs synthetic checks. Keep self-check off for touch testing. Temporary checks are not a permanent test suite.

## Reopen and run

Open `ARBrush.xcodeproj` beside this file, select **ARBrush**, connect/unlock a physical AR-capable iPhone, select it as destination, then Run. Enable Developer Mode, developer trust and camera access if prompted.

From this project root:

```sh
xcodebuild -project ARBrush.xcodeproj -scheme ARBrush -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/ARBrushBuild build
xcrun devicectl list devices
xcrun devicectl device install app --device <connected-device> /tmp/ARBrushBuild/Build/Products/Release-iphoneos/ARBrush.app
xcrun devicectl device process launch --device <connected-device> <app-bundle-id>
```

Use current device selection and Xcode bundle settings; no identifiers are recorded here. When free development signing expires, reconnect, select your Personal Team with automatic signing, and build/Run again to refresh signing and reinstall in place. Do not uninstall or erase app data.

## Future stage and restrictions

Future goal: natural external controller/stylus interaction, viewing creations through the phone, with freehand brushes and precise 3D pen/path design tools. **Not authorization to implement this now.**

No **git or gh commands**, repository setup, commits, pushes or publishing until explicitly requested. Continue the existing project and preserve features/app data.
