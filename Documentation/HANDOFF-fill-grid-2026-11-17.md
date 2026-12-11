# ARBrush handoff

Updated2026-11-17: extrusion discovery, reference display window, whole-Fill selection, bounded surface-extrusion/backend assessment and measured Run stages.
Previous menu/rotation repair and pending acceptance: [Documentation/HANDOFF-menu-rotation-2026-11-17.md](Documentation/HANDOFF-menu-rotation-2026-11-17.md). Earlier input/modeling records linked there.

## Scope / evidence discipline

Continued existing project after reading handoff, README and actual Brush, UI, renderer, grid, Fill/SmoothSurface and modeling code. User requests are not acceptance reports. Preserve the user-approved surface effect. Previous menu/rotation usability is still not explicitly accepted by the user; do not infer it passed because this iteration changes scope.

No git/gh, init/commit/push/publish, project recreation, uninstall/app-data erase. No RoomPlan/sharing/hardware/Boolean/topology editor added. Pre-edit backup `/tmp/ARBrush-before-fill-grid-20261117/`. Drawings remain memory-only; warning given before installation/restart, no save claim.

## 1. Extrusion entry restored

Code confirmed the old right rail only displayed Extrude when `extrusionReason == nil`.
- Selected path/object now always has the right-side Extrude action when the object operation level is active. Path/whole-Fill editing context also provides Extrude. Unsupported cases show a specific top status and accessibility reason rather than removing the action.
- Shared `ExtrusionEligibility` preflight distinguishes multiple objects, missing selection, unsupported Loft result/source requirement, open path, disabled Fill, nonplanarity, invalid/degenerate/self-intersecting contour and invalid generated Fill. Existing constructed extrusion can still edit its distance; no unsupported future type is advertised.
- Validate **before** leaving editing/creating preview so rejection retains current object/draft/edit selection. Nonplanar input is never flattened.
- Existing PlanarContour, concave cap triangulation, positive/negative extrusion geometry, direction/high-handle/numeric-height preview, cancel/confirm and Undo algorithms unchanged. Source boundary/parameter representation remains.
- Real-input logs: `EXTRUDE rejected` with reason, `EXTRUDE preview started`, then existing `MODELING confirmed` with height. Actual rectangle flow still needs user operation.

## 2. Calibration frame versus display window

Three independent concepts now explicit:
1. `ReferenceGrid.origin/yaw`: calibration frame, also existing Snap domain origin.
2. `gridPinned`: reference remains fixed in this session; no cross-restart localization claim.
3. `LatticeDisplay.center/extent/spacing`: display-only local X/Z offset and bounded range/cell size.

- Initial detected/manual calibration and legacy grid placement take X/Z from **current camera position**, projecting onto selected/manual height, not far cursor or detected-plane rectangle center. Detection still supplies height; yaw confirmation unchanged. Manual height remains labeled manual.
- Initial display offset0; calibration cancel restores earlier display offset along with original frame. Pin does not track later phone motion. Extent changes do not rewrite reference origin/yaw or Snap.
- Guides exposes **Move Display Window Near Me**. Outside the horizontal window, compact HUD entry also appears. Reposition requires a fresh normal pose; it only changes display center and dirty geometry, no AR reset/object transform/calibration/Snap change.
- Display center quantizes in reference-local horizontal coordinates:1 m for extents2–8 m,2 m for16 m,4 m for32 m. These steps are integer multiples of all supported cell spacings and the selected main-grid spacing. Quantization is also normalized when rendering after extent changes. This preserves line phase even when range/density changes. A2 m window still contains the phone after reposition; a constant4 m step would have left gaps, caught during implementation and covered by tests.
- No automatic continuous recenter: walk outside, explicitly move the window. Axes stay at the actual calibrated origin; they are not falsely relabeled as a new origin at the display center.
- Display dimensions are explicit: e.g. **horizontal4×4 m, height4 m** and **8×8 m, height4 m**. Height is `min(4,extent)`; sparse height references now match. Cell spacing is separate. No below-floor volume expansion.
- Snap remains10 cm in the **original calibrated cube**, independent of display window/extent. Guides reports actual horizontal dimensions and vertical ±halfExtent numerically, explicitly stating that visible remote grid is not an expanded Snap domain. Grid display/opacity/Snap/LiDAR switches remain independent. Studio's existing bounded camera-block LOD floor is separate, already fixed-phase; the explicit3D display window uses the shared reference.
- Original volume cap retained:1800 logical lines,14400 vertices/43200 indices. Invalid dense combinations reject before allocation; no silent unbounded geometry. Reposition does not change counts. Opacity remains material-only and defaults/migration remain80%.

## 3. Whole existing Fill selection MVP

One logical selectable Fill region per **unconstructed path**. Open path virtual-closure Fill is selectable if valid; its path stays open and is still rejected by planar extrusion until explicitly closed.

- Object mode still selects the whole object. Existing editing layer now has Points / Path Segments / Surface controls. Point/handle hit priority and bounded segment hit/t insertion are retained in point/segment modes; Surface mode ray-hits the Fill region rather than starting an anchor drag. Component mode/type is shown in status.
- Surface mode offered only for valid visible Fill without a construction. This is not individual rendered-triangle selection. Loft/extruded solids keep object/source-profile editing; no fake mesh component mode.
- Preset may enter whole-Fill selection **without converting or changing geometry**. Switching that preset to point/segment editing asks for the existing explicit reversible free-path conversion; cancel preserves it.
- Canonical front mesh ray-hit works from both sides, returning the same pathID. Double-sided display copies do not become separate targets.
- Selection highlight uses one reusable entity and cached offset front/back selection mesh, not per-triangle entities and not mutation of source Fill/Stroke/material properties. Normal offset0.6 mm avoids exact coplanar z-fighting. Helper bounded to8192 vertices/12288 triangles (double canonical4096/6144 cap), released when selection clears; original scene budgets unchanged.
- Quiet blank tap clears current surface/point/segment selection and highlight, retaining object/edit layer. Tool/object/level changes, Undo/Redo repair, deletion and Clear clear invalid region state. Turning Fill off/invalid returns to object selection instead of leaving an invisible editing target.
- No new surface deformation/interior-point/triangle editing capability. `SELECT whole Fill surface` logs one logical ID.

## 4. Free-surface extrusion and Manifold decision

[Detailed assessment with official sources](Documentation/SurfaceExtrusion-Manifold-2026-11-17.md).

**Deferred, no placeholder or free-surface solid claimed.** Canonical front data is available, but refined boundary loop, disk/vertex-fan validation, safe directional sweep/self-intersection checks and copied-cap/side budget validation are not implemented/verified. `boundaryCount` is original samples, not the subdivided boundary ring; naïve stitching would be wrong. Existing flat-normal solid display builder is not a validated welded topology backend. A restricted injective-direction backend is plausible; current rendering success is not proof of solid safety.

ManifoldCAD official sources: Apache-2.0, C++17/CMake, C FFI and owned/borrowed lifetime requirements; it expects manifold solid input and does not magically seal arbitrary patches. macOS Arm CI is not iOS proof; no official iOS job found in inspected workflow, no iphoneos/simulator build performed here. Adoption would need separate device arm64 and simulator arm64 (Intel simulator x86_64 if required) proof and packaging/bridge tests. No dependency fetched/compiled/integrated this turn; dependency-first/incremental times N/A. Existing planar geometry suffices for entry restoration. No Boolean expansion.

## 5. Measured Run stages, not guessed optimization

[Full timing table, commands, task totals and caveats](Documentation/RunTimings-2026-11-17.md). Raw `/tmp/ARBrush-fill-grid-timings.json`.

Same `/tmp/ARBrushBuild`, no Clean/new cache, sequential measurements:
- Focused final test executable compile11.271 s; execute0.244 s. Initial harness was also run and then recompiled after adding concave cases. No repeated all-nine-suite run for UI edits.
- First Debug this iteration13.051 s, existing cache (not cold).
- Actual one-UI-caption/catalog edit Debug6.145 s: **only ContentView.swift** compiled; SwiftCompile3.721, emit-module0.488, link0.294, CodeSign0.159 s task sums.
- Explicit no-change Debug probe1.517 s: no SwiftCompile/link/CodeSign. This probe is for diagnosis, not required on normal unchanged-source launch.
- Release delivery21.934 s: whole-module SwiftCompile19.268, link0.255, CodeSign0.067 s task sums. Current25-file Release module uses wholemodule; no build settings changed to advertise speed.
- In-place install1.331 s; process-launch command success0.292 s (host observed).
- Host observed first scene update1.160 s, first AR camera frame2.033 s, first fresh normal pose2.515 s after launch command. Device Brush-clock numbers0.254/1.154/1.635 s. These exclude earlier ARView property initialization and host numbers include bridge delivery; first scene update is **not** a GPU-present first-visible-frame instrument measurement.

Build Timing Summary sums can run in parallel; do not add them to wall time. Previous pure tests are manual agent commands, not an automatic Xcode Run test phase. Recommend Debug incremental for interaction work, Release for delivery/performance, stable cache. When sources/build and installed version match, launch directly with no build/install. Resolve exact lock/signature/developer-image errors; do not rebuild at random. One measurement is not a universal speed promise.

## Validation and preserved baseline

Focused `Tests/FillGridChecks.swift` passes all extent/spacing relocation/phase/resource combinations, original Snap identity, narrow2 m recenter containment, supported/unsupported extrusion reasons, ±rectangle and ±concave generated geometry, canonical nonplanar front/back Fill hits. No synthetic device sampling enabled. These tests **do not validate actual taps, selection feel, walking with a Pin, or rendered grid readability**.

Final existing-project Debug and Release builds passed. Deep/strict codesign and compiled English/zh-Hans424 entries/format signatures checked. Manifest `/tmp/ARBrushBuild/verified-fill-grid-2026-11-17.json`. No Swift/catalog edits after final Release build.

Unchanged hashes:
- SmoothSurface `87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a`
- FillGeometry `7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87`
- SpatialInput `b1079fe200ad25b90d0f39bf196bf36abed33485a5ff8ab84c0b191100fab0ef`

Keep center-Pen double/depth/handles, immediate Brush samples, menu/axis repairs, transforms/Pin, preset/extrusion/loft algorithms, Fill/Stroke/color, Snap, insertion/segments/multiselect/history, language/background/LiDAR, material reuse and all original complexity caps. No default pedestal restored. No gain/work-plane/streamline scheme restored.

## Installed version and actual device evidence

Final in-place Release installation **2026-11-17 19:50:21 EST**, bundle `com.ruoyu50.ARBrush`, paired iPhone13 Pro Max `1E27C65D-9554-520B-B02B-C8358F0F691F`; URL ends `07D66033-0FAD-41C3-A0D4-AFC3CC010351/ARBrush.app`. No uninstall/data erase.

Launch succeeded19:50:51 EST, PID5524. Live session42398, `/tmp/ARBrush-fill-grid-console.log`. Diagnostics1/self-check0. Actual startup reached fresh normal tracking and cursor dot/ring enabled once; later app inactivity is logged. **This is startup evidence, not user acceptance of new controls or a lock/unlock-cycle test.** App cache trace files remain available if host console disconnects. Do not restart just to reconnect logs.

## Next physical checks — grouped, wait for feedback

First only **one preset rectangle**:
1. Tools → Create Shape → Rectangle → Confirm; tap object if needed.
2. Visible Extrude → adjust signed height via existing yellow handle/numeric field → Confirm.
3. Undo should remove the extrusion change while retaining the rectangle. Report whether entry was found, preview appeared, height/confirm completed. Logs: MENU / EXTRUDE / MODELING confirmed / HISTORY.

Then reference window:
- Set a far Pen cursor, begin calibration; display should center near phone projection on selected floor, not that cursor.
- Confirm Pin, walk around/outside; no automatic grid rotation/phase movement. Use Move Display Window Near Me. Artwork, calibrated origin/yaw and Snap domain must remain; grid lines align on fixed world positions. Check4×4×4 and8×8×4 labels, density limits, camera/Studio/opacity.

Then whole-Fill selection:
- Select free path → Edit → Surface → tap inside front/back Fill: one whole region highlighted. Blank clears current region, retains object/edit mode. Point/handle/segment modes still work, insertion shape/history retained.
- Preset Surface entry must not convert; point/segment request must explicitly ask. Fill-off, Undo/Redo, delete, tool switches remove stale highlight. Constructed solids have no fake per-triangle face mode.

User outcomes have **not yet been reported**. If these fail, collect actual trace and repair before expanding modeling. Free-surface extrusion/Manifold remains an assessed future stage, not an accepted implemented capability.
