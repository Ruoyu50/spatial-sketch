# ARBrush handoff

Updated 2026-11-03, current build at 20:51:45. Continue this existing project. Earlier detailed records are preserved in [Documentation/HANDOFF-history-2026-11-03.md](Documentation/HANDOFF-history-2026-11-03.md); all earlier “no Fill/Snap” scope gates there are superseded by the latest user request.

## User feedback and scope

Actual latest feedback: old UI was bulky; pen hit an unclear “depth out of safe range” stop; user requested automatic curves/default Fill, separate Fill/Stroke, guides/topology/Snap and object-first/multi-anchor selection. These requests are now implemented in code, **not yet physically accepted by the user**. Earlier abandoned gain modes, work-plane constraints and streamline stay removed. New reference grid is display/optional Snap only, never a drawing constraint. No angle limit or mapped-tip point-distance limit was reintroduced.

No git/gh, repo initialization, commits, pushes or publishing; no uninstall/app-data erase; no external hardware or full surface modeler. Drawings remain in memory only; diagnostic cache files are not drawing save/load support.

## Depth diagnosis, evidence and fix

Read actual touch path: CanvasHoldGesture → Brush.beginDrawing → inherit candidate/selected point camera distance or initial setting → current camera projection + relative touch → ScreenDepthInput.tip → world-space sampler/editor. The signed net forward input is dot(C-C0,f0), with f0 frozen at down; finger relative drag is 1:1 UIKit points. Actual tip = C + current screen ray * initial radial distance. Camera translation is already in C, so it is not added again to radial distance. Rotation changes the ray but not signed depth input. Stored geometry is never moved to compensate the live screen cursor.

The old live console did **not** contain the specific reported depth-error event. Do not claim an exact physical cause was reproduced. Code evidence did expose two inconsistent checks: a nominal initial-distance + signed-travel range 0.10–6 m, versus actual camera distance 0.10–8 m. The nominal quantity was not the distance used for placement, and an inherited 6–8 m point or sufficiently negative nominal travel could terminate despite an otherwise valid camera-relative point. Pure regression tests reproduce these false-rejection conditions; that is automated evidence, not the user's captured failing touch.

Fix:
- Removed the unused nominal-range termination, retaining the existing finite physical radial distance range **0.10–8 m**; did not make that range unbounded. Initial UI setting remains **0.15–4 m**, default **0.35 m**.
- For a new gesture inheriting a candidate/edit reference outside radial bounds, hold its world position and keep confirmed data. Give “已到最近绘制距离，向后移动手机继续” or “离候选点太远，靠近后继续”. Recompute its actual distance while held, resume once in range, rebase cursor/touch at the held position and initialize the camera baseline once at recovery to avoid a jump. No draft deletion/re-touch requirement.
- Nonfinite coordinates, unusable tracking/pose, raw camera translation discontinuity >25 cm/sample, behind-camera inherited point and resource limits remain guarded. A behind-camera held point is not sampled; user is told to turn back toward it. No orientation-angle or mapped-tip-length threshold.
- Pure model clamps numeric distance to the same physical range with a small floating-point tolerance; live inherited gestures use holding/recovery to avoid a clamp-induced jump.
- Logs: `DEPTH baseline` contains tool, inherited flag, initial/relative distance, zero net at baseline, bounds. `DEPTH boundary` contains tool, start distance, measured current camera distance, range and held state. `DEPTH resumed` records recovery. `INPUT sample` records signed net displacement, nominal `inputDepth` (diagnostic reference only), actual `cameraDistance`, screen/world coordinates and point count. `inputDepth` must not be interpreted as world-Z or used as a second placement offset.

## UI and selection model

- Main bottom bar: Brush/Pen/Select segmented picker, Undo/Redo, tool-parameter button and secondary menu. Small top status + “指引”. Pen draft shows only finish/close; cancel-draft lives in the menu. Clear is a secondary menu action with explicit destructive confirmation and is not undoable.
- Distance, brush/new-path color, automatic curve strength, Fill/Stroke appearance, selection properties and guides are on demand. Panels are real system sheets, fixed 300-point height with scroll content and Done, not persistent transparent overlays. Main visible control backgrounds have bounded hit shields; closed panels leave no intercept view. Contextual object properties/edit-path/multiselect appear only for a selected object.
- Object-first selection: click a pen object's Fill or Stroke to select its single path ID; same object may then be dragged as a whole. Fill is picked by front/back ray/triangle intersection; Stroke by expanded screen segment distance, including segments with endpoints outside the viewport. Use actual hit point as translation pivot, not an offscreen centroid. No anchors for unselected objects.
- Explicit “编辑路径” enters node/handle level. Node/handle hits precede object surface; selection tolerance is 24 UIKit points. “完成编辑” returns to object level. Tool switches cancel uncommitted edits, retain confirmed objects/drafts, reset selection editing/multiselect mode and never silently delete a draft.
- Anchors/handles remain separate from geometry. Green outlines/selection rings, cyan handles, pink Snap marker and yellow candidate distinguish state. `showHandles` only changes guide display/hit targets, not path data.

## Automatic pen, Snap and closure

- Nodes have corner / automatic / manual-smooth kinds. Default is automatic. Local tangent bisects neighboring normalized chords; handle length is bounded by the shorter neighbor distance / 3 times curveStrength (default 0.65, adjustable 0–1). Near reversals collapse auto handles instead of generating spikes. Endpoint tangents use their adjacent chord.
- Append/delete/move recompute automatic nodes. Manual handle editing changes that node to manual and retains explicit-handle flags; future automatic recalculation/appending/closing does not silently overwrite those handles. Corner and automatic are explicit options in object/path editing properties. Manual smooth preserves opposing handle length while keeping directions collinear.
- Pen still uses hold → candidate preview → release-confirm. Existing candidate screen position/distance is inherited at the next down, not reset to center. Candidate is a full proposed path so automatic changes to adjacent segments and Fill are visible. The formal draft's display is hidden while the candidate replaces it, but formal data/history remain unchanged until confirmation. Cancel restores the confirmed display.
- Snap is independently enabled by default and independently switchable. Targets: current path start (closure priority), other anchors/endpoints and optional nearest displayed reference-grid intersection. The current pen draft's last point is excluded as its own Snap target.
- Screen entry <=18 points with radial depth difference <=8 cm; hold/exit <=26 points and <=12 cm. Sticky identity and grid-point identity avoid edge flicker; closure can supersede an unrelated sticky target. Screen overlap at very different depth is rejected. Pink target highlight and “松手闭合路径 / 吸附锚点 / 吸附参考格” feedback.
- Candidate near draft start with >=3 nodes previews closure. Only release closes; it reuses the first anchor and does not append a duplicate last point. Explicit close remains available with Snap off. Confirm/cancel clears transient Snap state.

## Path data, Fill and actual topology

Each BezierPath stores ID, world anchors/incoming/outgoing handles and kinds/explicit flags, closed/finished state, automatic strength, independent FillStyle(enabled,color,opacity) and StrokeStyle(enabled,color,width). Geometry is derived, never the only retained representation.

- Fill defaults enabled, color inherited from new-object color, opacity 0.30. Stroke defaults enabled, same starting color, world width 8 mm (adjustable 1–30 mm). Fill opacity adjustable 0.05–0.90; independent colors and enabled switches. Last visible appearance cannot be switched off. Stroke cannot be disabled before a valid Fill exists.
- With >=3 noncollinear valid points, open paths show translucent Fill using virtual last→first closure for triangulation, without changing `closed` or adding a formal Stroke edge. Formal close defaults both styles enabled. Edits update both derived displays together.
- `FillGeometry`: clean consecutive duplicate boundary samples and repeated closing vertex; PCA best-fit parameterization via bounded Jacobi eigen iterations; detect near-degenerate projected area, nonadjacent projected overlaps/self-intersections; ear-clip a simple projected concave polygon. Triangles reference the original **3D boundary samples**, not flattened positions.
- Noncoplanar default is a deterministic piecewise triangular patch over that parameterization. There are **no interior smoothing vertices** in this version. It is not a unique, minimum-area or smooth interpolating surface, may show triangulation creases, and rejects contours whose best-fit projection overlaps. Holes are not supported. These are explicit limitations, not silent flattening or a general surface editor.
- Front normals are area-weighted; renderer creates explicit back vertices with inverse normals and reverse winding. Tests check indices, winding, finite normals and picking from both sides. Transparent unlit materials are cached with a 64-entry bound.
- Failed Fill does not remove editable path data. State explains crossing/overlap/degeneracy/budget/failure. If Stroke is off and a later edit invalidates Fill, an **orange dashed auxiliary outline** remains selectable; it does not toggle/pretend to be formal Stroke. Repair, enable Stroke or Undo to recover.
- Actual topology is generated from unique triangle edges, not decorative grid lines. It is shown for the selected object only, at 0.8 mm normal offset and 0.6 mm world line width, as one bounded line mesh. Independent from reference grid and LiDAR.
- Reference grid: optional single finite world mesh, 2 m square / 10 cm spacing / 42 lines, placed once when enabled at the current camera/depth. No constraint or object transform. Hiding guides does not change geometry or LiDAR state; hiding the grid also removes its optional Snap targets.

## Multiselect and edit history

- In Select + path-edit mode, first direct finger DOWN on blank canvas is **modifier only**, never painting or moving geometry. Its identity stays primary. A second direct finger taps an anchor of this same selected path to toggle membership. That second identity is fixed until release; tap movement <=12 points. Releasing the primary does not transfer roles; selection set stays. A third finger/cancel ends modifier without geometry changes. Brush/pen creation still cancels on multifinger input.
- Explicit main contextual multiselect switch supports one-finger anchor toggles. Object panel also has a collapsed “锚点列表 · 辅助选择” with an accessible multiselect toggle and labeled/checkmarked anchor buttons, so single-hand/VoiceOver selection does not depend on tiny canvas markers or a two-finger chord. VoiceOver physical testing remains pending.
- Group translation derives every sample from the starting document and one shared delta. Selected anchor positions and associated handles retain their relative offsets; external automatic neighbors may update. Whole-object movement uses all its anchors. Handle editing targets one node; selecting a handle narrows the group.
- Global history retains latest 64 operations, including automatic tangent changes in the same anchor/edit transaction, append, implicit/explicit close, finish/cancel draft, corner/automatic/manual kind, group/object/handle drag, delete and Fill/Stroke/curve properties. One full drag is one commit; cancellation rolls it back. Continuous property slider edits coalesce; property-panel dismissal commits any pending appearance transaction. Selection/highlights do not enter model history.
- App inactive/background and AR interruption/failure cancel the native recognizer as well as the edit transaction/modifier; no old finger role is automatically resumed. Undo/Clear retain established resource-release behavior. Brush Undo releases its GPU mesh and Redo reconstructs bounded samples. Clear releases active/redo strokes, all path data/displays/previews/selection/history, retaining pedestal and LiDAR/session references.

## Bounds and performance

- Combined 128 drawing objects, 20,000 formal sampled points. Brush 1,024 points/stroke; pen 64 paths, 64 anchors/path, 1,024 editable anchors total. Cubic adaptive De Casteljau target 2 mm world flatness, depth <=10, <=1,024 display samples/path. Invalid/overflow mutations rejected, not silently truncated.
- Fill boundary <=256 samples/path, <=254 front triangles, no internal vertices. Formal double-sided Fill vertex reservation <=16,384 across document; one candidate adds at most 512 Fill vertices within a separate fixed preview bound. Candidate curve samples reserve scene sampling capacity.
- Actual selected topology <=765 unique edges (helper hard cap 768), <=3,072 line vertices; grid adds 168 vertices. One stroke/fill/wire model per pen object, three reusable preview models, one grid model and five 2D overlay shape layers. No entity per anchor/sample/line.
- Active curve/Fill/preview rendering and edit mutation <=15 Hz, final release forces final update. Unchanged objects retain meshes. Materials reused with bounded caches. Spatial brush deadband 2 mm after immediate first point; no laggy streamline reintroduced. Live FPS/memory on complex scenes remains unverified.

## Build, automated checks and current device state

- All five implementation stages built successfully in the existing project. Final signed Release build **succeeded 20:51:45**, local codesign verification passed. Only build warning: AppIntents extraction skipped (no dependency).
- Latest-source vs executable timestamps checked; SHA-256 manifest `/tmp/ARBrushBuild/verified-fill-ui-2026-11-03.json`.
- Final **in-place install succeeded 20:52:14; app launched successfully 20:52:19** on paired iPhone 13 Pro Max. No uninstall/data erase. Diagnostics=1, synthetic self-check=0. Live console session `10300`, file `/tmp/ARBrush-fill-ui-console-2026-11-03.log`. Do not relaunch over the user's in-memory test work.
- Retrieved startup UI capture `/tmp/ARBrush-fill-ui-startup.png`: compact main bar/status are within safe areas without overlap. Camera content was black in this early startup capture; it does **not** establish whether the later camera feed/tracking is usable. Need user confirmation after scanning. Panel-open layouts, portrait/landscape, iPad and dynamic type still need physical review.
- Three automated executables passed: `SpatialInputChecks` (mapping, projection, no angle limit, false nominal-range rejection regressions, numeric near/far clamp/tolerance and stroke/mesh bounds); `BezierChecks` (3D handles, unequal smooth lengths, closure/deletion, snapshots/caps); `FillChecks` (concave area, nonplanar/PCA boundary preservation, two-sided winding/normals/indices, front/back Fill picking and concavity exclusion, exact topology edges, duplicate/degenerate/crossing/nonfinite/budget rejection, auto/manual tangents, group invariants, Snap entry/exit/depth/closure priority).
- These are math/data tests, not UIKit gestures, real phone motion, visual Fill sorting, VoiceOver, multi-touch role dispatch or end-to-end Undo/Redo acceptance. No new-version user feedback recorded yet.

Run from project root:

```sh
swiftc ARBrush/SpatialInput.swift ARBrush/StrokePath.swift ARBrush/StrokeMesh.swift Tests/SpatialInputChecks.swift -o /tmp/ARBrushSpatialChecks
/tmp/ARBrushSpatialChecks
swiftc ARBrush/SpatialInput.swift ARBrush/BezierPath.swift Tests/BezierChecks.swift -o /tmp/ARBrushBezierChecks
/tmp/ARBrushBezierChecks
swiftc ARBrush/SpatialInput.swift ARBrush/BezierPath.swift ARBrush/DesignSettings.swift ARBrush/FillGeometry.swift Tests/FillChecks.swift -o /tmp/ARBrushFillChecks
/tmp/ARBrushFillChecks
```

## Next physical test groups — guide briefly, record feedback, fix before continuing

1. First confirm camera image/tracking/cursor after scanning. Pen at 0.35 m: create a few anchors, move phone forward/back with candidate held, check no old nominal-depth stop; open/close tool panel, then touch canvas where panel was. Verify compact layout, immediate brush first point, no touch ghosts. For near-boundary recovery, approach an already-confirmed virtual candidate then hold and back away; expect short guidance and natural resume with draft retained, not forced restart. Compare actual DEPTH/INPUT logs.
2. Default automatic curve and Fill: create a five-point concave outline, preview virtual closure without formal closing Stroke, snap near first point then move away/cancel (must remain open), release near first (must close without duplicate). Repeat noncoplanar by phone depth motion. Compare surface and screen feedback; no claim of exact minimum surface.
3. Object click on Fill vs Stroke; independently switch styles/colors/width/opacity, reject disabling the last appearance. Drag object, Undo/Redo. Deliberately create crossing/degenerate shape; editable/orange recovery outline must remain and be selectable. Reference grid/topology/LiDAR toggles independent; topology matches actual triangles and does not z-fight badly.
4. Enter Edit Path; handle/anchor priority. First blank modifier hold + second anchor taps, fixed roles, release preserves group; same via explicit toggle and accessible anchor list. Move group and inspect relative positions/handles; one Undo/Redo. Cancel drag with extra touch or background; restore whole uncommitted move. Brush/pen multitouch must still prevent content creation.
5. Sustained limits/FPS/memory, transparent front/back Fill appearance/occlusion, touch layout after sheet dismissal, phone rotation/landscape and VoiceOver remain pending. Never mark synthetic tests as physical passes. Record each user result and observed log event separately.
