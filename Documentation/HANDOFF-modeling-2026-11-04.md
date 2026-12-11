# ARBrush handoff

Updated 2026-11-04. Continue this existing project; no recreation. Prior recovery/surface/language record: [Documentation/HANDOFF-recovery-surface-language-2026-11-03.md](Documentation/HANDOFF-recovery-surface-language-2026-11-03.md); earlier records remain linked there.

## Latest actual user feedback / constraints

User reports **current surface effect is very good**: preserve its algorithm/effect as the baseline. Reference cage looks tilted and too small. Requested basic transforms, presets, planar extrusion, limited loft, studio background, and separate RoomPlan evaluation. This feedback is not acceptance of every earlier interaction, recovery or language behavior. No new physical acceptance has been received for this build.

Never run git/gh, initialize/commit/push/publish, recreate the project, uninstall or erase app data. No multiplayer, external controller, sculpting, arbitrary topology/face editor or placeholder tools. Drawings remain **in memory only**, not disk-saved; language preference persists. Do not restart during drawing tests expecting drawings to survive.

## 1. Calibrate → preview → Pin grid

Code diagnosis: old cage was only 0.6 m across and followed AR world axes, not camera attitude. No code evidence of continuous detected-plane reorientation; the user's perceived tilt has not been physically reproduced here. It lacked floor height and explicit room-heading calibration. Do not assert a confirmed sole device cause.

Implemented:
- AR world alignment explicitly `.gravity`; grid Y is always gravity vertical. Floor/table action chooses a classified horizontal AR plane when available, otherwise lowest/highest below-camera horizontal candidate. If none, explicit manual-height feedback; fallback is only a starting estimate (camera minus 1.2/0.6 m), not a claimed detected floor/table.
- X/Z origin initially under the current spatial cursor. Preview has numeric world height, manual yaw, explicit “use current horizontal heading”, full extent 4/8/16/32 m. Heading helper projects camera forward horizontally; no pitch/roll or compass alignment. Manual yaw must align room edges; no automatic room-edge recognition claimed.
- Pin freezes the reference transform. New frames/planes/view direction do not rotate it. Unpin/recalibrate/cancel alter only this reference, never artwork. Session-only Pin; no disk spatial anchor/relocalization.
- Three axes + coarse 3D cage (240 logical lines / 480 crossed ribbons) and a fixed near-floor 10 cm detail patch (82 lines). Four old guide models plus one reused detail model, no entity per point. Larger extent changes spacing, not line count. Studio has separate bounded LOD rendering below.
- Show/hide does not change Snap or LiDAR. Grid Snap still uses its independent 10 cm 3D lattice in the calibrated basis. It stays optional, not a work-plane constraint. No abandoned gain/streamline model returned.

## 2. Object transforms / selection

- On-demand Object Properties → Transform. Move, rotate, uniform positive scale; world axes default, X default move/rotation axis. Free move uses screen XY plus existing depth; numeric Free move uses the displayed reference X axis. Scale is uniform, 0.05–20× per operation; no negative/zero or single-axis scale.
- Common center is the world AABB center of selected generated geometry. Green center cross + projected RGB X/Y/Z gizmo; text reports m / degrees / scale. Local basis: preset plane; first planar edge/normal for free planar contours; initial world basis for nonplanar free paths, then retained through transforms. Multiobject local axes use last active object; all share one center/matrix.
- Explicit object multiselect and accessible list in Transform. Turning it off collapses to current valid active object; ordinary single clicks/list choices replace the group. Object taps only select: dragging requires explicit Transform, avoiding direct node edits that would desynchronize preset definitions. Path-node multiselect remains distinct.
- Continuous canvas drag takes one before snapshot and one release history operation; cancel restores it. Numeric Preview/Apply/Cancel and sliders coalesce preview edits; final update on release. Tool/axis/space/history/language/lifecycle transitions cancel unfinished transforms. Preview never transforms AR world.
- Canonical nodes, preset frames, loft snapshot transform, extrusion distance, Fill/Stroke, hit geometry and bounded selection outlines update together. Uniform scale includes world Stroke width. Existing Brush strokes keep their original Undo/Clear behavior; new whole-object operations target the existing selectable path/preset/model objects, not a new brush-object editor.

## 3. Preset contours

Menu → Create → Preset: Circle/Ellipse (four cubic Bezier arcs, standard kappa), Rectangle/Square, regular 3–12-gon. Dimensions 0.02–4 m, width/height lock, polygon radius/width with equal height; view/horizontal/vertical placement and in-plane angle. Cubic circle approximation is not an exact rational circle or a sparse polygon. In-plane angle rotates a frozen placement basis, not each new camera attitude.

One reused candidate preview, canvas relative drag/phone depth positions it, explicit Confirm/Cancel. Confirmed presets can reopen parameters. Parameter edits remain an uncommitted preview until confirmation (one history transaction), not accumulating formal replacements. `PresetDefinition` is canonical; derived Bezier nodes are rebuilt from it. Explicit Convert to Free Path removes the preset definition before anchor/handle editing, with Undo. No conflicting editable duplicate geometry.

## 4. Planar extrusion

Object Properties → Extrude: preview default +0.2 m, signed numeric distance/slider, or close panel and vertical drag (2 mm per screen point). Explicit Confirm/Cancel. Reopen Extrude to change distance; retains profile and extrusion parameter.

- Closed simple planar contours only, including valid free pen profiles; 0.5 mm plane tolerance applied to sampled boundary and handles. Bezier contour sampling targets 1 mm, <=256 boundary samples. Nonplanar/self-intersecting/degenerate input rejects without replacing original.
- Signed distance ±4 m, minimum magnitude 1 mm. Concave caps use existing validated ear clipping, **not a convex fan**. Correct signed side/cap winding, double-sided display, whole-solid outline/hit/highlight. Changes drive both Fill and Stroke; free node edits that invalidate planarity are refused by document validation.
- Does not replace nonplanar free Fill generation; no bevels, booleans or arbitrary surface extrusion.

## 5. Limited two-profile loft

Select two independent presets via Transform → object multiselect/list (or object-group action), then Object Properties → Loft. Explicit candidate/Confirm/Cancel; never automatic on parallel objects.

- Both closed/simple on separate parallel planes: <=~2° normal mismatch (`abs dot > .9994`), >=1 cm plane separation. Ellipse↔ellipse, matching polygon/rectangle side counts, and triangle↔hexagon. Other pairs, arbitrary free contours, holes, branches, >2 sections or nonparallel planes give a reason. No unsupported placeholders.
- Ellipses: 96 equal approximate arclength samples; polygons: 8 subdivisions per sector of larger contour, preserving source corners (triangle↔hex: 48). Winding normalized, best radial start alignment, explicit integer start-offset adjustment. Corner correspondence shifts use whole key sectors; no raw-index bridging. Reject ring collapse/fold and inward/degenerate side faces.
- Up to 6 UI transition steps (internal hard max 8), **linear ruled interpolation** between sections, not a smooth/minimum-surface solver. More steps improve display of the ruled patch, not a claim of a new smooth interpolant. Flat face normals are explicit; old smooth Fill algorithm remains separate. Optional caps; defaults to side surface only. Boundary/corner outlines, not fake parameter curves.
- Source profiles retained with IDs, hidden by default while result displayed; Show Sources restores them. Result stores independent confirmation-time snapshots. Later source edits do not silently change result. Explicit Refresh From Sources uses their current world geometry and resets result transform; it can reposition the result, and is still a cancellable preview. Reopening invalid/missing source refresh retains last valid snapshot with feedback. Deleting/Undoing result restores source visibility.

## 6. Studio background

Menu → Background → Infinite Studio. Flat environment + finite 256 m floor + three bounded reference LOD layers (10 cm near, 1 m middle, 4 m far, fade by layer, max 64 m grid radius). Separate Studio Grid switch. Grid origin/yaw/world phase fixed; display window changes at 4 m block boundaries using reused meshes, not continuously sliding grid coordinates. Minor block transitions/fade quality require device review; not claimed perfectly seamless infinity.

- Same ARSession and world, no resetTracking, no document/entity transforms or Clear. Camera image hidden with RealityKit background color; phone tracking/input continue. Studio is visual infinity, not tracking through walls.
- Save/restore camera-mode scene-understanding/render options and frame semantics. Studio disables reconstructed-mesh occlusion, removes old ARMeshAnchors, disables person occlusion and uses no person frame semantics. No RoomPlan/proxy occluders exist in this app. Virtual object depth and virtual floor remain normal depth-tested geometry. LiDAR toggle disabled in Studio, prior value retained and restored when returning to camera.
- Background switching does not itself clear works, selection, Fill/Stroke, Snap or guide settings. Safely cancel unconfirmed drag/transform; confirmed works remain. Physical real-wall occlusion and camera/Studio round trips are unverified.

## 7. Path insertion / RoomPlan evaluation

Path edit → selected segment midpoint insertion uses exact De Casteljau split in full world 3D; adjacent affected handles become manual to avoid automatic reshaping. <=64 nodes, one Undo. Closed final segment supported. Presets require conversion first; loft result uses parameters/sources. No arbitrary surface-interior point/line/face editing.

**RoomPlan capture deferred**, no scan/proxy UI added. Apple supports [sharing an ARSession](https://developer.apple.com/documentation/roomplan/roomcapturesession) and [stopping without pausing that session](https://developer.apple.com/documentation/roomplan/roomcapturesession/stop(pausearsession:)). SDK confirms shared-session initializers. It would be inaccurate to claim the API cannot share a session. Current missing integration/validation: capture configuration changes, run/stop/interruption ownership with this controller, and measured world-frame relationship of preview/confirmed proxies while existing works remain fixed. Core modeling has not yet had physical acceptance, so do not introduce the second capture lifecycle now. A later isolated integration must prove these points before generating any proxy. No invented furniture or background geometry.

Future only: single-axis scaling after basic transforms stabilize; broader loft correspondence; RoomPlan structure proxies/visibility separate from occlusion; arbitrary face topology, sculpture/push-pull. No new placeholder buttons for those.

## Preserved baseline / resource boundaries

`SmoothSurface.swift` SHA256 `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a` and `FillGeometry.swift` `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87` match the pre-turn `/tmp/ARBrush-before-modeling-20261104` backups **unchanged**. Free Fill retains continuous MVC interior, fixed 3D boundary and curved parameter lines. Constructed solids do not pretend to have that parameter network; debug actual triangle topology remains independent.

Preserve relative finger XY + phone signed net forward depth, no rotation gate, 0.35 m default / 0.15–4 m starting distance, inherited safe depth holding, immediate brush first dot, world anchors, automatic/manual nodes, Snap, path multiselect, Fill/Stroke/colors, original recovery, pedestal, LiDAR, protected Clear and Undo/Redo. No disk drawing save.

Bounds: 1,024 brush points/15 Hz mesh updates, 20k aggregate sampled/generated budget, 128 brush+path objects, 64 paths, 64 nodes/path, 1,024 nodes, latest 64 history operations. Modeling front mesh <=4,096 vertices /6,144 triangles, aggregate two-sided Fill <=65,536 vertices, one extra bounded preview. Joined modeled outlines <=8,194 vertices /98,304 indices; cached per-object outline/Fill supports picking without per-frame model rebuilding. Preview/drag geometry throttled to 15 Hz plus final update. Guide/LOD meshes fixed count; materials bounded/reused; Clear removes model/preview/helper caches. No entity per sampled point.

UI: original Brush/Pen/Select + Undo/Redo remains the main toolbar. Create/Background in More; transforms/construction only in object panel, contextual preview actions while active. Panels scroll; actual narrow-screen/large-type layouts still require review. All new UI uses String Catalog, en/zh-Hans/system behavior unchanged; current 244 catalog entries with matching format signatures. Camera-purpose localization retained.

## Automated evidence / physical tests

Build and deployment details appended below. Code checks and math are **not** actual touch or visual acceptance.

Passed six pure executables:
- SpatialInput: projection/depth A–E, orientation, signed net movement, guards/debounce/endpoints/tube caps.
- Bezier: 3D controls/manual unequal lengths, closed/delete/history snapshots/limits.
- Fill: concave/PCA 3D boundary, two-sided winding/rays, invalid domains, automatic tangents, node groups/Snap.
- Surface: true curved interior, exact retained boundary, concave/long/seam, flips/parameter curves/bounds, 3D grid axes.
- State: node single/group replacement/collapse/recency, language fallback/persistence/bilingual catalog.
- Modeling: cubic circle accuracy, world/local frame rotation, group common pivot, positive scale guards/snapshots; positive/negative concave extrusion with reversed input winding, bad distance/nonplanar/self-cross rejection; bounded circle/ellipse/triangle→hex loft including opposite winding, negative plane separation, small contours, collapse/unsupported pairs; exact 101-sample 3D De Casteljau equivalence; fixed gravity grid/count.

Pure geometry test compile dependencies now include Modeling.swift because BezierPath retains typed construction data:
```sh
# For NAME = Bezier, Fill, Surface, Modeling:
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift ARBrush/Modeling.swift Tests/NAMEChecks.swift -o /tmp/ARBrushNAMEChecks
/tmp/ARBrushNAMEChecks
swiftc -O ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
swiftc ARBrush/SelectionPolicy.swift ARBrush/Localization.swift Tests/StateChecks.swift -o /tmp/ARBrushStateChecks
/tmp/ARBrushStateChecks
```

Physical groups, wait for feedback between groups:
1. Grid only: scan room/floor → Guides → floor/table → set yaw and extent → Pin → close panel → walk/turn around. Axes should remain vertical/room-aligned, no view-follow rotation; show/hide/recalibrate must not move work. Report tilt, drift, clutter and size before further modeling tests.
2. Create circle/rectangle/triangle/hex; confirm/cancel. Select objects, numeric move/rotate/scale and canvas drag, world/local and shared pivot. Undo/Redo/cancel; check Fill/Stroke/picking/anchors align. Toggle object multi→single and node multi→single separately.
3. Extrude rectangle and planar concave pen loop +/- distances, edit preview/cancel, caps/side visibility. Reject nonplanar profile without losing it. Then two parallel contours and triangle→hex loft: correspondence offset, no cracks/flips/twist, caps/source visibility/snapshot refresh/Undo.
4. Camera↔Studio repeatedly with confirmed works, real wall/table obstruction, virtual occlusion, Snap/guide/LiDAR restoration. Repeat lock/unlock and touch cancellation in both backgrounds and languages. Include parameter-panel layout/dynamic type. Existing world-anchor/input and recovery regression checks remain pending.

### Current deployment / evidence

- Existing-project incremental Release build succeeded **2026-11-04 14:28:28 EST**. Codesign deep/strict verification passed. Only build warning: unused AppIntents metadata extraction (no framework dependency).
- Final Swift/catalog/project SHA-256 and signed executable inventory: `/tmp/ARBrushBuild/verified-modeling-2026-11-04.json`. Verified sources predate executable; both compiled en/zh-Hans Localizable resources exactly match all **244** source entries. Original surface core hashes verified unchanged.
- In-place install succeeded after **14:30:08** on paired iPhone 13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`; no uninstall/data erase. Launch succeeded **14:30:30**, PID **16410**. Actual diagnostics enabled, synthetic drawing self-check disabled.
- Active console session **16754**, log `/tmp/ARBrush-modeling-console-2026-11-04.log`. App bounded cache trace remains `Library/Caches/ARBrushDrawingCheck/trace.txt`. Keep session/app running for user tests.
- Startup logs: inactive→active, recovery waiting→fresh normal frame→cursor visible; one later limited-tracking interval returned to usable pose/cursor visible. This is actual startup state evidence, **not a lock/unlock or gesture acceptance**.
- Copied startup screenshot `/tmp/ARBrush-modeling-startup-2026-11-04.png`: landscape 812×375, side safe areas41/bottom20; Chinese compact toolbar/status fits. Taken during initial recovery with dark camera image, so it cannot validate later camera exposure, modeling panels, English/large type, grid or surface visuals.
- First requested physical group is grid calibration/Pin only. No user result for this build yet. Do not advance reported acceptance to transforms/extrusion/loft/studio until actual feedback.
- Subsequent live device events (not agent-generated samples): three brush gestures logged `Press-time sample ... points=1`, release and world-anchored finalization (26/550/88 samples), followed by UI Clear-menu/Clear events. This confirms event delivery and finalization logs, not visible first-dot quality, static-phone conditions, control-isolation acceptance or user-reported feel. A later near-bottom canvas press also appeared; assess its cancellation context with user feedback rather than treating it as a passed control test.
- That near-bottom press subsequently ended with `Finger entered controls or left canvas`, finalized two brush samples, then app became inactive. No auto-resume/drawing event observed in this excerpt. It is cancellation-path log evidence only; the precise physical intent/location relative to the toolbar remains unknown.
