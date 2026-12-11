# ARBrush handoff

Updated 2026-11-09, opacity-crash / circular-controls / calibration iteration. Continue existing project. Prior UI/insertion/extrusion record: [Documentation/HANDOFF-usability-2026-11-09.md](Documentation/HANDOFF-usability-2026-11-09.md); older modeling/surface history linked there.

## Latest user request and evidence boundaries

Preserve the user-approved smooth surface effect and existing Brush/Pen/path insertion/Fill/Stroke/Snap/multiselect/presets/extrusion/limited loft/history/languages/background/LiDAR. Fix opacity crash first, then circular tool/axis controls with **no transform sliders**, half-height scrolling, horizontal yaw-following new presets, removal of default pedestal, and minimal startup reference calibration. Optional actual room boundaries are evaluated/deferred, not claimed implemented.

Never git/gh, init/commit/push/publish, recreate project, uninstall or erase app data. No controller, multiplayer, sculpture/topology modeler or RoomPlan lifecycle. Drawings remain **in memory only**. User must be warned before installation/restart that in-memory work does not persist; this warning was given before deploying this iteration. No disk drawing save claim.

## 1. Opacity crash: actual device report + isolated repro + fix

**Device evidence** retrieved via supported `xcrun devicectl device info files --domain-type systemCrashLogs`, then `device copy from`, not private filesystem scraping. Latest available ARBrush report at retrieval: `/tmp/ARBrush-crash-evidence-20261109/ARBrush-2026-11-09-201827.ips`, capture time **20:18:26.3374 EST**. Main-thread `EXC_BAD_ACCESS / SIGSEGV / KERN_PROTECTION_FAILURE`, explicit message **“Thread stack size exceeded due to excessive recursion”**, repeated **`Brush.gridOpacity.didset`** frames after Combine Published setter. Five ARBrush reports were listed; newest one inspected, not all reports fully symbolicated.

**Code/isolated evidence:** old `@Published gridOpacity.didSet` assigned the property itself, including an unconditional clamp assignment. New pure check uses a deliberately bounded old-style observer (8 reentries), confirming Combine wrapper behavior without crashing the test process. This is separate from the actual device report; actual report already establishes recursive stack exhaustion.

**Fix:** `gridOpacity` is `@Published private(set)`, no observer. `setGridOpacity` normalizes finite/clamped input **before** one guarded Published assignment, persists it and marks appearance dirty. UI uses explicit Binding setter. Audited other Published observers: kind/axis/space have change guards; transform-value cancellation clears its before-snapshot before resetting it; grid height/yaw/size mutate reference data rather than themselves. The previous show-grid initialization's bounded reentry is guarded by existing reference and explicit visibility check. No remaining same-property observer assignment found in app code; bounded old probe exists only in Tests.

**80% default / migration:** `ReferenceAppearance` normalizes invalid input to .8, clamps [0,1]. Key `ARBrush.referenceGridOpacity`; one-time marker `ARBrush.referenceGridOpacity.version=1`. Missing/unversioned approximately .4 becomes .8; other old custom values preserved. After marker, every chosen value including .4/0 survives. Legacy unversioned explicit 40% cannot be distinguished from old default, so it also migrates once; no repeated forcing. Device preference copied before deployment showed opacity and version keys **absent**, not an actual persisted .4 on this device. Migration of stored .4 is automated fixture evidence, not a claim that the device had it.

**Real alpha semantics:** every camera/studio reference layer uses exactly requested opacity; no ×.18/.5/.9 or studio hidden gain. Colors and line widths distinguish main/fine/axes/height/far detail. At 1 use opaque material, 0 disables guide visibility; no object appearance or Snap/Pin/occlusion change. Guide materials bypass the object-color dictionary, replacing only fixed existing components; no cache of continuously varying slider floats. Geometry/reference caches separate from appearance and do not regenerate reference meshes for opacity changes. Studio background floor itself is not a guide and keeps its own material.

Continuous actual device slider drags 0↔100%, brightness at 80/100, memory/FPS and no recurrence **remain required physical checks**, not passed by preference tests or source alpha values.

## 2. Circular tool and transform controls

Main toolbar now three circular Brush/Pen/Select icons with short labels, selection fill plus icon/name (not color only), VoiceOver name/selected trait/hints. Visual tool circles32, minimum hit44×52; Undo/Redo/More 44-point hits. Tool parameters are first item in More; Create stays first-level top entry, contextual actions remain discoverable. No large segmented main tool control. Narrow/large-type/left/right-hand layout still needs actual review.

`AxisControls.swift` uses native UIControl immediate touches, not a timed long press or a slider/track. Rotate HUD directly exposes colored **X/Y/Z letters**, mode menu and World/Local menu, exact-value entry and operation Cancel/Confirm. Visual axis circles36, separate52-point hit cells with gaps. Center gizmo is larger (64-point projected directions, active-axis highlight), **display only**, no touch handlers or requirement to hit tiny/overlapping 3D projections.

Gesture semantics:
- Down: snapshot current preview, select axis, increment0; no geometric jump. Small spatial deadband5 points classifies direction, no timer.
- Vertical rotation drag: −dy×0.5 degrees, always derived from that gesture's before document, not accumulated frame deltas. <=15 Hz + forced final update. Readout **Δ angle** denotes gesture increment, not absolute world Euler attitude. Release creates one pending Undo step.
- Initial left drag beyond28 points and horizontal dominance locks **shortcut** mode. Initial vertical dominance locks continuous mode; no oscillation/back-and-forth mode switching. On entering shortcut, restore gesture-start snapshot before previewing a chosen increment, so no double rotation.
- Temporary common angles0/30/45/90/180 with explicit +/- sign selector. Finger enters a highlighted target then release confirms; no valid target cancels current gesture and preserves prior completed steps. Menu opens above the controls toward canvas with bounded width300, not a sliding adjustment rail. Visible labelled **Angles** button provides tap access; tap sign then value is an accessible alternative. Values are increments about selected axis in the displayed coordinate frame. Zero no-op creates no meaningless Undo.
- Touch cancel/interruption/axis-space-kind change restores current unfinished gesture. Previously released preview steps stay. On app inactivity, cancel current touch/numeric sample but retain earlier preview steps and transform mode for recovery. Switching tools/starting another operation commits previously completed steps after canceling current unfinished gesture. Explicit operation-level Cancel still restores entry document; Confirm flushes bounded pending steps into regular history. No two conflicting commit layers.
- Move: X/Y/Z button vertical drag maps2 mm/point with m readout; free canvas movement remains available in mode menu. Scale: one distinct scale-symbol circle, exponential factor `exp(-dy*.008)`, clamped .05–20×, no fake per-axis uniform scaling. Exact values remain optional text inputs, **no transform sliders anywhere**, including temporary UI. Rotation/scaling no longer accept ambiguous canvas swipes; canvas guides point to circular controls.
- VoiceOver adjustable actions apply5° /1 cm /1.05× increments on the addressed axis, with selected/value feedback. Control/window hit testing prevents these touches from becoming brush or pen input.

Actual UIKit hit layout, quick-menu global hit rectangles, menu edge/hand occlusion, direction thresholds, continuous feel and cancellation ordering are **not accepted from code alone**. Both hands, orientations, Chinese/English and dynamic type need physical test. Extra small widths or very large accessibility fonts may require rearrangement; do not solve by restoring sliders.

## 3. Half-height sheets

All parameter/guide sheets retain320-point/large detents and visible top grabber, now `presentationContentInteraction(.scrolls)`, content ScrollView full-width with size-aware bounce. Standard swipe-down dismissal plus a44-point **x close** accessibility button; removed textual Back to Canvas button. Closing only ends the sheet's appearance edit coalescing, never confirms/cancels modeling/transform operation. Property descriptions explicitly say closing does not submit.

This is the API/code change, **not proof** of physical scroll/grabber/slider arbitration. Verify scrolling all content while half-height, horizontal opacity slider not expanding sheet, controls not drawing, orientations/large type. System overscroll behavior still needs real observation.

## 4. Horizontal new presets / no default object

New shape default `.horizontal`, normal world gravity Y. `HorizontalPlacement` keeps latest useful camera yaw; yaw computed from horizontal forward projection only, ignoring pitch/roll. Below .2 horizontal projection, hold last useful yaw rather than flipping. Latest valid yaw is tracked even before creation. Initial no-history yaw may be0 until a useful view, not a room-alignment claim.

New unconfirmed horizontal preview updates heading <=15 Hz; angle offset rotates about the plane's **local normal / world Y**, not world Z. Finger/phone placement center input unchanged. While holding a placement drag, preserve current yaw-follow basis instead of restoring touch-start basis. User offset preserved through follow and explicit direction changes. Confirm freezes world nodes/frame, follow flag off. Reopening existing preset parameters never re-enables automatic yaw follow. Explicit alternative placement directions remain; only newly chosen horizontal previews may follow. This is separate from object transform Local axes (parameter-plane local Z is its normal).

Stopped calling `placeModel` and removed its loader/plane-anchor/fallback-box runtime method. No statue/pedestal or substitute generated on launch. Existing `pedestal.usdz`/source assets retained untouched as unused historical resources; no unknown files deleted. Plane detection/tracking/artwork unaffected. README no longer instructs waiting for a statue.

## 5. Startup calibration / limited wall assistance

Session-only startup card: **Scan → Ground height/vertical confirmation → Room heading → Preview → Pin → Create**. Skip available throughout; no forced scanning. Create disabled until Pin/Skip, canvas input gated while wizard visible. Skip leaves explicit **Reference space not calibrated** feedback unless restoring an earlier calibrated Pin.

Distinct components:
- Vertical from `ARWorldTrackingConfiguration.worldAlignment=.gravity`, no compass heading.
- Ground candidate from stable horizontal observations, prefer classified floor; unclassified horizontal must be explicitly confirmed as floor. Table/furniture classifications not silently treated as ground. Manual height labelled **relative to AR session origin, not a scan result**, starts at existing height or0; no estimated floor passed off as detection. User confirms height and vertical separately from heading.
- Room heading from stable **classified wall** normal projected horizontally, quarter-turn equivalent closest to existing guide heading; explicit “Use stable wall heading” button, never silently applied. Alternatively aim along a room edge and accept current horizontal view heading, with1° manual fine-tune. AR initial axes/compass are not accepted automatically as room yaw. Explicit heading choice required before Preview/Pin.
- Pin freezes reference data. Later scans/camera angles do not rotate it. No tracking reset, document transform or scene recreation. Recalibration explicitly starts a new wizard and stable-sample collection; Skip restores prior grid, visibility, Pin and calibration flag. App resume does not reopen wizard/overwrite a completed Pin. No cross-restart location persistence.

`PlaneStability.swift`: at most64 tracks, area>=.25m², >=6 observations spanning1.5s, normal/plane-offset stability checks (3° /2.5cm), expire after3s on new observations. Wall heading additionally area>=.5m², classified wall, near-horizontal normal. Collect <=4 Hz while calibration visible. Existing ARSession now detects horizontal **and vertical** planes. Only transition logs for availability/Pin/Skip, not per-frame logs.

**Room framework boundaries are deferred.** Current wall assistance supplies only a heading suggestion, no wall rectangles/intersection/corner entities. Stable observed wall normal is insufficient evidence of a real room corner or finite wall boundary; plane extents can grow/merge and furniture/coverage remain uncertain. No reliable multiwall/floor coverage has been physically validated. This avoids inventing a complete room or rendering every AR plane's rectangle as real architecture. No RoomPlan added. Later explicit scanning/validation needed for deduplicated observed intersections; no placeholder scan/modeling buttons.

## Preserved baseline / resources

SmoothSurface SHA256 `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`; FillGeometry `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`, unchanged from user-approved baseline. No surface/modeling algorithm rewrite.

Keep instant Brush first dot/tube, relative finger XY + signed net phone depth, no phone rotation angle gate, stored world points, De Casteljau insertion, formal endpoint closure/corners/manual controls, blank deselect/multiselect, Fill/Stroke/material reuse, presets/planar concave extrusion/restricted linear loft, global/pending Undo/Redo, two backgrounds/real occlusion restore/LiDAR, language settings and lock recovery.

Bounds retained:1,024 stroke samples;20k aggregate generated/sample count;128 objects;64 paths/64 anchors per path/1,024 total anchors;64 history/pending steps; model4,096 front vertices/6,144 triangles; global two-sided Fill65,536 vertices; one bounded candidate; outlines8,194 vertices/98,304 indices; mesh updates15 Hz/final flush. Added stable-plane store64 entries, fixed3 axis cells and <=5 shortcut targets + sign. No entity per point/plane, infinite geometry or float-alpha cache.

## Automated checks and pending physical evidence

Eight pure suites passed: SpatialInput, Bezier, Fill, Surface, Modeling, State, Usability, **AxisCalibrationChecks**. Includes old bounded Published reentry; new opacity normalization and one-time migration/respecting later40/custom choices; direction lock/no press delta/units/scale guard; repeated-preview incremental rotation; gravity-horizontal yaw/vertical-view hold; stable plane confidence/offset reset/expiry/furniture rejection. Existing nonplanar Fill/caps/concavity/loft/insertion/world math limits still pass.

These are not actual touches or optical-alpha/readability/gesture acceptance. No new-version user physical result yet. Full source/compiled language resources and format signatures verified at final build. New tools, buttons, calibration and errors translated via existing English/zh-Hans catalog; manual/system preference behavior retained.

Pure tests NAME=Bezier/Fill/Surface/Modeling/Usability/AxisCalibration:
```sh
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift ARBrush/Modeling.swift ARBrush/CurveInteraction.swift ARBrush/AxisInteraction.swift ARBrush/PlaneStability.swift Tests/NAMEChecks.swift -o /tmp/ARBrushNAMEChecks
/tmp/ARBrushNAMEChecks
```
SpatialInput and State compile commands unchanged in previous handoff. No user touches simulated on the phone; synthetic drawing self-check stays0.

## Next physical groups — one at a time

1. **Opacity only first:** temporarily Skip startup calibration, Guides→3D reference on; default80, drag0↔100 repeatedly, return80/100. Confirm no crash, visibly strong main lines, no object/material/Pin/Snap changes. Phone perspective/brightness/FPS matters. Log actual feedback separately from code proof. Do not proceed to rotation until this passes.
2. Create rectangle, Transform→Rotate; X/Y/Z without Parameters; down no jump, vertical drag, tap axis retains previous steps; initial left gesture→signed common angle→release, miss/cancel retains prior preview; tap Angles alternative; operation Cancel/Confirm, Undo/Redo, active interruption. Move and uniform scale have m/factor feedback. Left/right hand, narrow/landscape/dynamic type and control isolation.
3. Half-height Guides scroll to all lower content without expansion, horizontal opacity drag, top grabber height change, swipe/x closes without confirming/canceling operation. Both languages.
4. New rectangle stays horizontal, unconfirmed yaw follows but pitch/roll does not; near-vertical hold stable, offset retained; confirm then move/turn phone and edit existing parameters without follow restarting. No default statue/box.
5. Recalibrate: detected vs manual height, classified-wall suggestion vs aimed/manual yaw, preview around room→Pin; normal perspective is not orientation drift. Skip and restore previous Pin, no artwork movement. Lock/unlock after Pin must not restart wizard or change axes; global/pending history/background regressions. No actual room boundary framework acceptance claimed.

### Latest deployment / current test state

- Existing-project incremental signed Release build succeeded **2026-11-09 21:09:52 EST**, deep/strict codesign verification passed. Only warning: unused AppIntents metadata extraction. New scope contains no project recreation/signing/target change.
- Current Swift/catalog/project + executable SHA256: `/tmp/ARBrushBuild/verified-axis-opacity-calibration-2026-11-09.json`. Sources precede executable. Compiled en/zh-Hans exactly match all **347** source entries; format signatures checked. Original surface hashes unchanged.
- In-place install succeeded after **21:12:05**, paired iPhone 13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`; no uninstall/data erase. Launch succeeded **21:12:42**, PID10534. Console session **98167**, `/tmp/ARBrush-axis-opacity-calibration-console-2026-11-09.log`, diagnostics1/self-check0. Keep running for physical testing; do not relaunch while user has in-memory artwork.
- Supported post-launch app-preference copy shows **opacity .8, migration version1**. Prior keys were absent. This is actual initialization/persistence evidence, **not repeated slider-touch or optical brightness acceptance**.
- Startup screenshot `/tmp/ARBrush-axis-calibration-startup-20261109.png`: 375×812 portrait Chinese layout shows all three circular tools, Undo/Redo/More and calibration Skip/manual controls; no default statue/box. Initial camera image dark while restoring; screenshot does not prove later camera quality or successful plane detection. Rotation/menu/half-sheet/English/dynamic-type layouts still need physical tests.
- Initial logs show active recovery waiting for fresh pose, no opacity crash on launch. First requested group: Skip startup temporarily, wait/scan for usable pose, Guides reference on; verify80% and continuous0↔100% drags/appearance. No user result received yet. Proceed to rotation/scroll/yaw/Pin groups only after feedback; do not report hand feel passed from source/math.
