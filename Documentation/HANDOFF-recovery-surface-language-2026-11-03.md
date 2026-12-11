# ARBrush handoff

Updated 2026-11-03. Continue the existing project; do not recreate it. Earlier Fill/UI records are preserved in [Documentation/HANDOFF-fill-ui-phase-2026-11-03.md](Documentation/HANDOFF-fill-ui-phase-2026-11-03.md), with still older history linked there. Current scope below supersedes earlier “no surface” restrictions only for this bounded Fill-quality improvement, not a full modeler.

## Latest actual user feedback

User reports camera, basic cursor/input, depth handling and input after panel dismissal are generally normal; Snap is normal. This is specific positive feedback, **not acceptance of all tools**. Reported remaining problems: cursor disappears after lock/unlock, surface/mesh appearance unnatural, multi→single retains old group, 2D reference grid inadequate. New-version fixes below have automated/code evidence but still need user physical feedback.

No git/gh, repository initialization/commit/push/publish, uninstall or app-data erase. No controller/stylus, sculpt/extrude/face-edit tools or placeholders. Drawings remain in memory only. User-authorized language preference is the only new persisted setting.

## 1. Lock/unlock recovery

Code evidence: previous active-resume path did not clear a stale `sessionInterrupted` flag, and cursor refresh could silently return for old/limited frames. There was no new physical reproduction captured before the fix; do not call code diagnosis a confirmed sole device cause.

Implemented:
- Observe both UIApplication resign/become-active notifications in addition to existing scenePhase. On suspend, finalize valid brush samples, retain confirmed pen nodes, cancel candidate/uncommitted point drag, commit pending appearance edits, cancel native touch roles and clear live sampling state. Never delete confirmed artwork.
- Resume clears stale interruption gate, marks recovery epoch, runs existing AR session configuration **without resetTracking, anchor deletion or scene recreation**. Interruption-end and session-error handling enter the same recovery process.
- Fresh normal frame newer than recovery epoch completes recovery; cursor anchor/child/overlay are reattached only if actually missing. While waiting, localized feedback says tracking is restoring and asks to scan slowly. Active recovery retries session run at most once per two seconds, without reset. Ordinary temporary loss of usable pose also gives waiting feedback and clears it when normal frames return.
- If a saved candidate/selected point is outside the camera view after returning, it is not moved. A real center-ray standby cursor appears with explicit “target outside view” feedback; turn to find the existing target. No tool switch or touch is required for an idle cursor to reappear.
- Logs `LIFECYCLE` transitions and `CURSOR state` only when state tuple changes (active/interrupted/recovering/tool/touch/dot/ring). Waiting/retry messages are not per-frame. Existing opt-in actual input logs remain at 4 Hz while held.
- Physical repeated lock/unlock, camera interruption ordering and low-light recovery remain pending. No Clear/restart workaround is used.

## 2. Selection mode and retained collection

- Mode (`multiSelect`), temporary modifier (`multiModifierActive`) and selected nodes are distinct. Explicit return to Single immediately collapses to the most recently actively selected **still-valid** member, using bounded recency history; no valid member clears selection. Highlights, handles, panel and drag target all read this same state.
- Every ordinary single-mode canvas click replaces the old collection, including clicking a node that belonged to a prior group. Old group members cannot move along with the new singleton. One-finger accessible list and canvas/two-finger selection use the same selection policy.
- Releasing only the temporary modifier keeps the collection, as previously agreed. Even when mode is already off, a retained temporary group makes the main contextual button offer **Single**; the accessible list also has an explicit Single action. This is separate from releasing the modifier.
- Mode changes cancel uncommitted drags/native gesture roles before changing the set. Tool switch, Clear, Undo/Redo, deletion and cancellation repair/clear invalid selection state. Undo/Redo preserve geometry semantics; selection/highlight is not geometric history.
- Pure `SelectionPolicy` tests cover replacement, addition/removal, last-valid recency, missing/deleted members. UIKit role timing, visual synchronization and actual single/group drag still need device acceptance.

## 3. Continuous Fill and curved surface parameter network

Diagnosis from code: prior Fill connected boundary samples directly by ear-clipped large triangles, with no interior interpolation. Area-averaged normals did not make those large triangles geometrically smooth. Some creases also originate in deliberate corner nodes, manual boundary tangents or invalid/self-overlapping boundary projection; those are not fixed by changing normals.

Current generation:
1. Keep existing bounded Bezier sampling and world-space boundary. PCA supplies a simple 2D parameter domain only; first projected boundary direction defines axes, avoiding a world-axis threshold switch during edits. Detect duplicates, near-degeneracy, self-intersection/projection overlap, and ear-clip concave domains as before.
2. `SmoothSurface.swift` builds a **mean-value-coordinate continuous interior interpolant** from the original 3D boundary samples. It evaluates new interior positions from that field, rather than linear averages across the old triangles. Boundary vertices stay fixed; inserted boundary points subdivide existing boundary chords, so the rendered Bezier approximation does not shrink/drift or open at the seam.
3. Shared-edge subdivision, at most five levels, targets 1 mm sampled centroid/edge-midpoint deviation. Hard per-path front limits: 4,096 vertices / 6,144 triangles. Planar contours do not need geometric subdivision; nonplanar contours get real curved interior geometry. Area-weighted smooth normals are computed on the resulting shared-vertex mesh. Both actual geometry and normals are tested separately.
4. Default **Surface Parameter Curves / 曲面参数线** are two clipped parameter-line families (seven levels per axis), sampled on the same fine rendered surface with interpolated normals and 0.8 mm display offset. Concave domains can split one line into multiple valid interior intervals. These are auxiliary parameter curves, **not editable NURBS or underlying quad topology**. No arbitrary segment is drawn across an outside interval.
5. Network bounds: <=64 curve pieces / <=2,048 segments per object. If clipping/sampling is unstable or would exceed limits, hide the entire network and explain why, keeping the Fill. If achieved surface error remains above 2 mm at the hard cap, report refinement limit and omit parameter curves rather than showing misleading lines.
6. Actual triangle topology remains an independent debug option (off by default), selected object only, <=4,096 edges; over-budget topology is omitted with feedback, never silently represented by a partial decorative grid.

Limits and caveats:
- This continuous interior field and its finite triangular display approximation are a default solution, **not unique, not necessarily minimum area, not a strict globally C2 finite mesh**. No interior editing/sculpting added. Arbitrary contours with projection overlap, holes, severe degeneracy or numerical instability may remain unsupported.
- When smoothing cannot be stably generated, keep the validated coarse boundary Fill with explicit fallback status and no false curved grid. Invalid Fill retains the editable path/Stroke or orange auxiliary recovery outline. Preserve intentional boundary corners; smooth boundary seam remains tied to the original closed sampled loop.
- Bezier boundary approximation remains 2 mm / 1,024 samples per path. Fill accepts <=256 cleaned boundary samples. Formal double-sided Fill reserves <=65,536 vertices globally; one candidate has a separate fixed <=8,192-vertex bound. Duplicate closing sample is removed consistently for budgeting. Original 20,000 curve samples / 128 objects / 64 pen paths / 64 anchors per path / 1,024 editable anchors remain.
- Changed geometry/preview updates at <=15 Hz with final release update. Cached surface geometry is reused for appearance/guide changes and picking. One curve-line model per object, not one entity per point. Materials remain cached with bounded capacity; no unbounded tessellation.
- Curved visuals, corner/closed-seam appearance, transparency/occlusion and phone FPS/memory remain physical tests; passing geometry tests is not appearance acceptance.

## 4. True bounded 3D reference cage

- Replaced the single 2D plane with a **0.6 m cube / 10 cm spacing**, three spatial line directions and three colored world axes (X red, Y green, Z blue). Gray lattice is translucent, axes thicker/brighter. Crossed ribbon geometry makes lines visible from different angles.
- 144 minor lattice segments + 3 major axes, merged into four fixed reused models (288 minor quads + 6 axis quads, 1,176 vertices total). No entities per lattice point/line, no infinite extension.
- Default off. Initially placed in front of current view at at least 0.6 m; orientation is AR **world axes**, not current camera axes. It remains world anchored while the phone rotates. Explicit Reposition changes only this guide, not artwork.
- Hiding it retains its reference origin and does not change Snap or LiDAR. Existing grid Snap, if available with Snap enabled, now rounds all three coordinates and stays independent of display visibility. Target highlight/feedback still identifies grid snapping. No work-plane constraint or old gain/streamline input returned.
- Clear/usefulness/depth layering and performance of this prototype cage need device feedback. If it is not useful/clear at acceptable cost, remove the display feature rather than replace it with a renamed 2D grid.

## 5. Simplified Chinese / English

- `Localization.swift` centralizes lookup/formatting. `Localizable.xcstrings` contains English and Simplified Chinese entries for tool names, menus, properties, statuses/errors, confirmations, Snap, recovery and accessibility. Dynamic counts/measurements use whole parameterized messages and selected locale, no language fragments stitched together.
- Menu → Language: Follow System / 简体中文 / English. Language endonyms stay recognizable. Default follows the primary system language; Simplified Chinese variants map to zh-Hans, unsupported languages (including Traditional Chinese in this first version) fall back to English.
- App preference key `ARBrush.interfaceLanguage` in UserDefaults persists manual choice. In-app change immediately refreshes text after safely ending unconfirmed input/pending appearance changes. No `.id` reset, Brush/ARView recreation, session run or scene/object transform is performed by the language change. Existing selection and Fill/Stroke/Snap/guide values remain.
- `InfoPlist.xcstrings` provides localized camera usage descriptions; compiled en/zh-Hans `InfoPlist.strings` verified. iOS controls its own permission/system dialog language; the in-app picker does not promise to override those dialogs.
- Project uses existing synchronized target/resources; known regions add zh-Hans. Automatic string symbol generation is off because punctuation-only key variants collided; runtime lookup still exclusively uses the String Catalog. No signing/team/bundle/target recreation.
- Long statuses wrap; option panels scroll, remain 300-point sheets, and no extra permanent canvas language control was added. Narrow-screen/dynamic-type and actual in-device English/Chinese panel layout still need review.
- Logic tests check immediate effective language, restart-equivalent preference reload in an isolated test UserDefaults suite, system fallback and complete bilingual catalog entries; printf argument types match. Physical manual choice across app restart and lock/unlock with both languages remain pending.

## Preserved behavior and future scope

Preserved Brush/Pen/Select input model, default 0.35 m / UI 0.15–4 m new distance, safe inherited 0.10–8 m depth holding/recovery, no angle gate, world-space confirmed geometry, automatic/manual/corner nodes, Fill/Stroke attributes, colors, Snap, global Undo/Redo, resource release, pedestal, LiDAR toggle and actual-touch diagnostics. No drawing disk save/load/export.

Future user goals **record only**: sculpt-like pulling/pushing/stretching of surfaces; adding points/lines on a surface and extending new faces/surfaces. No sculpt, extrusion, patch/vertex editor or placeholder buttons in this iteration.

## Verification and deployment

- Code/build checks and five pure test executables completed; final build/install timestamps and current console session appended below after deployment. Do not reuse the preceding version's console as evidence for this one.
- `SpatialInputChecks`: unchanged spatial input/projection/depth safeguards and sample/mesh caps.
- `BezierChecks`: editable 3D handles, unequal manual smoothing lengths, closure/deletion/snapshots and limits.
- `FillChecks`: concave area/ray selection, PCA 3D boundary, indices/back faces/normals, invalid contours, automatic/manual controls, group invariants and Snap tolerance/depth priority.
- `SurfaceChecks`: real curved interior vs old diagonal plane, exact original boundary, concave/nonplanar/128-sample closed loop, no local flips, hard limits, parameter curves on rendered Fill within offset, and all three 3D lattice axes/coordinates.
- `StateChecks`: last-valid selection/collapse/replacement vs addition, language fallback/manual persistence and catalog coverage. These do **not** test iOS lock events, touch role dispatch or perceived quality.
- Compiled en/zh-Hans Localizable/InfoPlist resources and matching printf parameter signatures verified. Physical layouts, permission wording and full gesture/history flows still unverified for this build.

Run from project root:

```sh
swiftc -O ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift Tests/BezierChecks.swift -o /tmp/ARBrushBezierChecks
/tmp/ARBrushBezierChecks
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift Tests/FillChecks.swift -o /tmp/ARBrushFillChecks
/tmp/ARBrushFillChecks
swiftc -O ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/SmoothSurface.swift ARBrush/FillGeometry.swift Tests/SurfaceChecks.swift -o /tmp/ARBrushSurfaceChecks
/tmp/ARBrushSurfaceChecks
swiftc ARBrush/SelectionPolicy.swift ARBrush/Localization.swift Tests/StateChecks.swift -o /tmp/ARBrushStateChecks
/tmp/ARBrushStateChecks
```

### Latest deployed build

- Final signed Release build succeeded **21:41:45**; local codesign verification passed. Only warning: AppIntents metadata extraction skipped (no dependency). Final source/catalog/model/project SHA-256 inventory: `/tmp/ARBrushBuild/verified-recovery-surface-language-2026-11-03.json`.
- Final in-place installation succeeded **21:44:24**, app launched **21:44:31** on paired iPhone 13 Pro Max. No uninstall/app-data erase. Diagnostics=1, synthetic drawing self-check=0.
- Running console session `82788`, full output `/tmp/ARBrush-recovery-surface-language-console-2026-11-03.log`; cached bounded trace remains `Library/Caches/ARBrushDrawingCheck/trace.txt`. Do not relaunch during user testing because drawings are in memory.
- Actual startup logs show inactive→active, stale interruption cleared, waiting for pose→fresh normal frame→cursor enabled. A later limited tracking frame hid the cursor with explicit waiting state, as intended. This is startup/recovery-state evidence, **not** an actual lock/unlock pass.
- Retrieved startup screenshot `/tmp/ARBrush-recovery-language-startup.png`: Simplified Chinese toolbar/status fits the 375-point-wide safe-area layout. Early camera image was black; snapshot is not evidence about later feed availability. The previous build's camera/basic input was reported normal by user. English panels, large dynamic type and language switch/restart remain physical tests.
- Both compiled `en.lproj` and `zh-Hans.lproj` contain 132 Localizable entries plus InfoPlist camera usage localization; printf types match. Five automated suites passed; StateChecks additionally exercises last-removed recency fallback.
- Subsequent real input: a down near the bottom of the view occurred while tracking was limited; input ended with the scan/retry prompt and totalPoints stayed 0. A later inactive transition was logged. This does not establish a lock/unlock outcome or retained-drawing pass. User was told to scan until the cursor appears before testing.
- User was asked to run **only first group: three lock/unlock returns with no canvas/tool interaction before cursor recovery**, preserving a confirmed drawing. Awaiting new feedback; no surface/selection/language physical acceptance claimed yet.

## Next actual test groups — one at a time

1. **First: recovery only.** With a confirmed stroke/path visible and current tool idle, lock → unlock → return. No touch/tool switch: cursor should reappear after a valid pose; temporary recovery text is allowed. Repeat three times; then repeat once during brush and once during a pen candidate/point drag. Confirm completed works stay, unconfirmed edit safely ends, and no auto-drawing. Compare LIFECYCLE/CURSOR log transitions. Wait for feedback before next group.
2. Select several anchors in known order → explicit Single → click another → move it: old members must stay. Remove the last selected node from group before Single to check most recent remaining valid member. Release temporary two-finger modifier retains collection, but Single button collapses it. Check accessible list, tool switch, cancel, Undo/Redo and deletion.
3. Same contours as before: planar concave, smooth nonplanar saddle, deliberate corners, long closed loop/seam. Compare Fill and Surface Parameter Curves; debug topology separately. Check boundary drift, creases, flip/overlap feedback and FPS/LiDAR, not just number of lines.
4. 3D cage on: depth layers/axes visible; turn/translate phone, guide stays world anchored. Hide/show retains position; explicit reposition does not move art or change Snap/LiDAR. Judge clutter/cost; discard if not useful.
5. Menu language switch while selecting/editing: confirmed geometry and selection/properties/Snap/guides stable; both UI languages, narrow/dynamic type, manual preference after restart, Follow System/fallback. Repeat lock/unlock in both languages. Do not relaunch over drawings expecting persistence; drawings remain in memory only.
