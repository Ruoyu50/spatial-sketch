# Spatial Sketch

Spatial Sketch is an experimental iOS app for drawing and modeling in augmented reality. Use Brush to draw freehand in 3D or Pen to place and edit cubic Bézier paths in the space around you. Inspect and edit your work in AR or switch to a virtual model view.

## Features

- Draw 3D strokes and Bézier paths with adjustable depth, automatic or manual handles, and open or closed contours.
- Select and edit objects, groups, anchors, and handles. Move, rotate, scale, or pin objects and undo or redo edits.
- Apply fills and strokes, create shape and solid presets, and use extrusion or lofting on supported profiles.
- Calibrate a gravity-aligned reference grid and use snapping, axis guides, and an optional 3D lattice.
- Switch between AR, studio, and virtual front, side, top, or perspective views. The interface supports English and Chinese.

## Requirements

- A Mac with Xcode 26.6, the project's development toolchain.
- A physical iPhone with iOS 26.5 or later and ARKit world tracking support. Enable Developer Mode and allow camera access.
- LiDAR is optional and enables physical occlusion on supported devices.

## Run on an iPhone

1. Clone this repository and open `ARBrush.xcodeproj` in Xcode.
2. Select the `ARBrush` target and choose your Apple development team under **Signing & Capabilities**.
3. Connect and unlock your iPhone, select it as the run destination for the `ARBrush` scheme, then choose **Product → Run** or press **⌘R**.
4. On the iPhone, grant camera access. Move the phone slowly to establish tracking, then calibrate the reference grid or tap **Skip**. Choose Brush to draw or Pen to place Bézier points.

## Current limits

- Artwork exists only in memory. Closing the app or restarting its process loses the current work. The app has no save, reopen, or export workflow for artwork.
- Language and guide-opacity preferences persist across launches.
- Extrusion and lofting support selected profile types and directions. AR tracking and occlusion depend on device capabilities and the environment.

## Code
- `ARBrush/Brush.swift`: shared input, tool dispatch, scene budgets, operation history.
- `ARBrush/BezierPath.swift`, `PenRenderer.swift`: editable cubic data and bounded derived displays.
- `ARBrush/FillGeometry.swift`, `DesignSettings.swift`: PCA/validated domain and guide/Snap math.
- `ARBrush/SmoothSurface.swift`: continuous interior interpolation, bounded geometry and parameter lines.
- `ARBrush/AxisControls.swift`, `AxisInteraction.swift`: native circular gestures and increment/yaw math.
- `ARBrush/PlaneStability.swift`, `CalibrationCard.swift`: bounded plane confidence and session-only reference calibration.
- `ARBrush/CurveInteraction.swift`: bounded point/control/segment hits and actual cubic parameter.
- `ARBrush/PenGesture.swift`: center ray/HUD geometry, double-tap/depth/handle state machine and shared candidate data.
- `ARBrush/VolumeLattice.swift`: bounded three-direction cubic-cell display, separate from Snap.
- `ARBrush/Modeling.swift`, `ModelingPanel.swift`: preset/transform/extrusion/limited loft data, math and contextual UI.
- `ARBrush/StudioRenderer.swift`: bounded world-phase LOD studio floor.
- `ARBrush/Localization.swift`, `Localizable.xcstrings`: persisted UI language and catalog.
- `ARBrush/SelectionPolicy.swift`: shared single/additive selection policy.
- `ARBrush/ARViewContainer.swift`: native single-touch input, cancellation and ARView hosting.
- `ARBrush/ContentView.swift`: full-screen controls and initial-depth setting.

## Tools
- Xcode 26.6, Swift, SwiftUI, ARKit, RealityKit
- Blender 5.1.2, headless (`Blender -b --python`), to generate the model and export glTF and USDZ
- `xcodebuild` and `xcrun devicectl` to build, install and launch

## Model credits
`models/pedestal.glb` and `ARBrush/pedestal.usdz` (a low-poly pedestal with a gold figure,
about 44 cm tall, now an unused historical asset) were made procedurally for this project with a Blender Python script.
They are original and use no third-party assets.
