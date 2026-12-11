# ARBrush handoff

Updated 2026-11-17: **menu tap / rotation repair only**. Existing project retained.
Previous center-Pen / position-Pin version: [Documentation/HANDOFF-center-pin-2026-11-17.md](Documentation/HANDOFF-center-pin-2026-11-17.md). That record contains preserved coordinates, modeling and limits.

## Actual user feedback — unresolved until physical retest

- Some menus only worked by holding and dragging to an item; ordinary taps after opening failed.
- Rotation tool could not be used normally.
- Angle choices were still horizontal; user requires a **vertical list**.

These are fault reports, not unfamiliarity. Do not claim device gestures fixed based only on builds/math. No new user acceptance yet. User-approved surface effect remains unchanged. No new modeling tools or input redesign this turn.

## Evidence before changes

Read current handoff, README, AxisControls, ContentView, native window canvas recognizer, transform snapshots/application/rendering/history and Pin policy.

Supported device copy retrieved `Library/Caches/ARBrushDrawingCheck/trace.txt` to `/tmp/ARBrush-menu-rotation-before-trace.txt`. Its bounded200 retained lines contain real Brush/control/lifecycle events, **no AXIS sequence**. They cannot establish which cancellation actually caused the reported rotation failure. No unique device root cause claimed.

Code evidence:
- Old quick choices were explicitly horizontal ScrollView/HStack.
- Shortcut release without a hovered target canceled the sample **and closed the menu**. Ordinary post-release selection was impossible through that flow.
- `onPreferenceChange` aborted for any own control width/height change >2 points. Numeric feedback could wrap in58 points; right ViewThatFits could choose another control tree as available height changed. These are concrete cancellation/dismantling risks, but the available old trace does not prove which fired on device.
- Window recognizer was receiving control touches and publishing cancellation state; parent HUD backgrounds also had empty tap recognizers. Actual interference with system menus was not isolated in the old trace. Removed these competition paths rather than blaming user technique.

Backup before edits `/tmp/ARBrush-before-menu-rotation-20261117/`. No git/gh used, no repo/project recreation, unknown file deletion, commit/push/publish, uninstall or data erase. No membership/purchase/TestFlight/App Store.

## Implemented repair

### Stable immediate axis ownership

- Native UIControl still captures one axis/finger at down, retains ownership outside its bounds, relative vertical delta from down. Up positive/down negative; rotate0.5°/point. No long-press wait or slider, no canvas drag needed.
- One stable right ScrollView/control hierarchy replaces duplicate ViewThatFits branches. The native control pauses ancestor scrolling for its own touch and restores the prior enabled state on release/cancel. No state-driven scroll enable/disable during a live drag; no delayed button delivery.
- Feedback has a fixed58×40 footprint. Own label/menu frame changes **never call abort**. Real window/ARView viewport/interface-orientation changes, UIKit cancellation, multiple fingers on the control, scene/tool/space changes and control removal remain cancellation reasons, with logs.
- Release includes final delta, commits one pending transform snapshot and preserves that preview. Cancel restores only the current gesture snapshot, retaining prior completed steps. Overall bottom Confirm/Cancel still commits or abandons the entire operation, respectively; this is intentionally distinct from touch cancellation.
- Existing object/world/local basis and actual `ObjectTransforms.apply` path retained. Single pinned object rotates about stored fixed pivot; Move remains blocked. Groups with a pinned member remain unsupported with a reason. No global AR/world change.
- Identity numerical transforms (0°/zero move/scale1) restore baseline without adding a fake metadata-only history step. Per-gesture Undo/Redo still uses bounded pending history; Undo/Redo explicitly cancels an unfinished axis sample first.

### Vertical, tap-ready angle list

- Actual vertical ScrollView/VStack of0°,30°,45°,90°,180°, >=48-point scaled rows, explicit positive/negative toggle, axis/increment label and close button. No horizontal angle list remains.
- Left-direction decision locks shortcut mode and restores the gesture snapshot before preview. It cannot oscillate back to continuous rotation.
- **A:** left swipe → release with no valid row → current sample restored, menu stays open as a standard tappable popover.
- **B:** tap Angles → standard tappable popover.
- **C:** optional held slide into a visible row → release confirms once; inline list expands inward, bounded to actual safe window, with scroll clipping disabled in right rail. Post-release A/B list scrolls vertically when space is short.
- Click action consumes `quick` before applying, and rejects while held. Native release and Button action cannot both apply one choice. Zero increment is a no-op. Miss release keeps the menu; blank/popover dismissal or close button closes without modeling/drawing.

### Ordinary menu clicks / input isolation

- Create Shape, coordinate-space and More/language entries now use standard click-open popovers with ordinary full-width >=44-point Button rows, not hold-only Menu tracking. Close selection before its action. Existing supported operations only; no placeholders.
- Tools expansion remains one ordinary toggle; a temporary canvas backdrop dismisses it on blank tap without drawing. Detailed panels unchanged. Native HUD background shields block gaps without adding competing tap recognizers.
- `CanvasHoldGesture.shouldReceive` excludes noncanvas controls **before** recognition; `canPrevent` returns false so it cannot cancel unrelated native/SwiftUI menu gestures. Still monitors a second finger while actual canvas input is tracked. No blanket input capture over the finished/closed canvas.
- `canvasControlTouched` cancels actual pending canvas input/first-tap pairing, without rewriting unrelated Published selection state on every UI touch.
- Menu IDs gate canvas starts while any menu is open. Outside dismissal touch cannot add a Pen point, change depth, select/move an object or draw a Brush stroke. Menu removal clears its flag.

## New real-input diagnostics

Diagnostics enabled on deployment; **synthetic drawing remains off**. In app container:
- `Library/Caches/ARBrushDrawingCheck/interaction-trace.txt`: newest320 interaction records, separated from frequent Brush sampling.
- Existing `trace.txt`: newest200 pipeline/lifecycle records.

Log chain:
`AXIS_UI down` → `AXIS began` (gesture ID, axis, world/local, snapshot, targets, pivot, Pin) → `AXIS_UI direction` (dx/dy) → throttled `TRANSFORM applied` (actual increment, matrix column, first world node, changed flag) → `RENDER synchronized` or error → `AXIS ended` (commit, value, retained, pending step count, cleared snapshot).

Rejections log inactive/snapshot/nonfinite/selection/Pin/geometry/resource reasons. Native cancels identify UIKit, real viewport, removed/dismantled control etc. Menu opens/selections and Undo/Redo recorded. Applied/render sample logging <=4 Hz each plus final events; geometry still15 Hz/final, no every-frame history or entity creation. Logs establish CPU model/mesh synchronization, not a substitute for observing the actual object on screen.

Use supported devicectl appDataContainer copy to collect after the user's rectangle test. Do not restart just to attach a console if in-memory work is present.

## Preserved scope / limits

Surface hashes unchanged:
- SmoothSurface `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`
- FillGeometry `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`
- SpatialInput/Brush math `b1079fe200ad25b90d0f39bf196bf36abed33485a5ff8ab84c0b191100fab0ef`

Center-aim Pen/double-tap/depth/handle data model, Brush, surfaces/Fill/Stroke/colors/Snap, path insertion/segments, transforms/presets/extrusion/loft, multiselect/history/Pin, language, grid/calibration/background/LiDAR remain. No RoomPlan/hardware/topology/sharing tools. Opacity normalization80%/material cache remains. World anchoring/recovery not reset. Existing point/path/mesh/lattice/history caps unchanged; menus bounded, native backgrounds reusable, no per-point entities.

Drawings remain **memory only**; warning given before this installation/restart. No app-data erase and no new save claim.

## Automated vs physical verification

- Existing-project Release build succeeded after syntax corrections; no project regeneration. `/tmp/ARBrush-menu-rotation-build.log`.
- Focused AxisCalibrationChecks passed: direction lock/up-positive/increment composition, opacity/yaw/plane protections. This is math/state evidence, **not native touch/rotation acceptance**. Did not present prior nine-suite results as proof of this repair.
- English/zh-Hans catalog405 entries and format signatures checked; compiled strings exact match, deep/strict codesign passed. No surface/Brush math changes. Final source/executable manifest `/tmp/ARBrushBuild/verified-menu-rotation-2026-11-17.json`.
- Physical menu tapping, X/Y/Z motion/release persistence, left-swipe→release→tap, tap-entry90°, one-step Undo, cancel and pinned-object rotation **await user retest**. No post-fix rotation trace generated synthetically.

## Next actual test: ONE rectangle, before other menus

1. Use one selected rectangle (if needed Tools → Create Shape → Rectangle → Confirm). Tap Rotate.
2. Hold X immediately drag up/down: actual object changes about X; release keeps preview. Repeat Y then Z. No need to touch canvas.
3. Left swipe an axis, release without selecting: vertical list stays. Tap45°.
4. Tap Angles entry and tap90°.
5. Undo once: only the90° operation is removed (45° and earlier drags remain).
6. Test touch cancellation/current-gesture rollback; overall operation Cancel is deliberately a separate whole-operation rollback. Confirm, then Pin object and Rotate: fixed pivot, geometry rotates.
7. Menu/axis/blank-dismissal touches must not add Pen points/strokes/depth edits.

Ask for actual outcomes/axis failure point first, collect interaction trace, repair failures before broader menu regression. Only after this passes, revisit Tools/Create/World-Local/More/language/blank dismissals, portrait/landscape/large fonts and existing drawing regressions.

## Current installed device version

- In-place installation succeeded following **19:08:47 EST on2026-11-17** to paired iPhone13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`, bundle `com.ruoyu50.ARBrush`; final installation URL ends `1CA4E065-E119-41D1-A0E9-B8D6EE5C427A/ARBrush.app`. `/tmp/ARBrush-menu-rotation-install-2026-11-17.log`. No uninstall/data erase.
- Launch succeeded **19:10:07 EST**, PID5401. Diagnostics1/self-check0. Live console session **62103**, `/tmp/ARBrush-menu-rotation-console-2026-11-17.log`.
- Final manifest rechecked after launch: zero source/executable mismatches. Existing source project/build/signing retained; no provisioning purchase or upload.
- Initial startup is waiting for fresh normal tracking; no post-fix input events or rotation acceptance inferred. User should foreground app, point at a lit textured room and allow tracking; can explicitly skip reference calibration for the isolated rectangle test.
- Wait for the user's single-rectangle rotation results before other-menu regression. Collect `interaction-trace.txt` after the real gestures. If host console is lost, copy app cache without restarting the app. Do not silently call this repaired on-device until user's feedback and the input/apply/render/release trace support it.
