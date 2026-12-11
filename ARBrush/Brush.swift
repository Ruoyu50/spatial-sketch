import ARKit
import Combine
import RealityKit
import UIKit
import OSLog

/// Owns the session and bounded drawing resources. All mutations occur on the main actor.
@MainActor
final class Brush: NSObject, ObservableObject, ARSessionDelegate {
    let arView = ARView(frame: .zero)
    @Published private(set) var viewpoint:ViewpointChoice = .ar
    @Published private(set) var viewProjection:ViewProjection = .perspective
    @Published var whiteModel=false {didSet {guard oldValue != whiteModel else {return};penDirty=true;applyBrushDisplay();renderPen(force:true)}}
    private var modelCamera=ModelViewportCamera()
    private lazy var modelViewport=ModelViewportRenderer()
    private var savedViewportTool:DrawingTool = .select
    var virtualViewActive:Bool {viewpoint != .ar}
    private var activeCameraTransform:simd_float4x4 {virtualViewActive ? modelCamera.transform(size:arView.bounds.size):(arView.session.currentFrame?.camera.transform ?? matrix_identity_float4x4)}
    private var controlMenus:Set<String>=[]
    var controlMenuPresented:Bool {!controlMenus.isEmpty}
    private var interactionLines:[String]=[]
    private var lastAxisTrace:TimeInterval=0,lastAxisRenderTrace:TimeInterval=0
    private var axisTraceID="none"
    var hudTop:CGFloat=70,hudBottom:CGFloat=80
    var hudFrames:[String:CGRect]=[:]
    var usableCanvasCenter:CGPoint {
        let frames=hudFrames.mapValues {arView.convert($0,from:nil)}
        let rect=UsableCanvas.rect(bounds:arView.bounds.inset(by:arView.safeAreaInsets),top:frames["top"],bottom:frames["bottom"],rail:frames["rail"])
        return CGPoint(x:rect.midX,y:rect.midY)
    }
    @Published private(set) var penDistance:Double=0.35
    @Published var transformAxesVisible=false
    private struct FreeTurn {
        let before: BezierDocument
        let pivot: SIMD3<Float>
        let ids: Set<UUID>
        let viewport: CGSize
        let orientation: UIInterfaceOrientation?
        let phoneStart: PhoneTranslationRotation?
        var finger: FingerRotation
        var appliedRotation=simd_quatf(angle:0,axis:SIMD3(0,1,0))
    }
    private var freeTurn: FreeTurn?
    @Published private(set) var freeRotationInput: FreeRotationInput = .finger
    @Published private(set) var phoneRotationActive = false
    private var poseReference: (id: UUID, yaw: Float, angles: SIMD3<Float>)?
    @Published var backgroundMode:BackgroundMode = .camera {didSet {if oldValue != backgroundMode {changeBackground()}}}
    private lazy var studioRenderer=StudioRenderer(view:arView)
    private var studioReference:ReferenceGrid?
    private var savedStudioOptions:ARView.Environment.SceneUnderstanding.Options?
    private var savedRenderOptions:ARView.RenderOptions?
    private var cameraFrameSemantics:ARConfiguration.FrameSemantics=[]
    @Published var brushWidthMM:Double = 8
    @Published var strokeDisplay:BrushStrokeDisplay = .vivid {didSet {
        guard oldValue != strokeDisplay else {return}
        applyBrushDisplay();penDirty=true;renderPen(force:true)
    }}
    @Published var color: UIColor = .systemPink
    @Published private(set) var status: String?
    @Published var occlusionEnabled = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
        didSet {
            endDrawing(reason: "LiDAR control")
            configureSession()
        }
    }
    @Published var tipDistance: Double = 0.35 {
        didSet {
            penDistance=min(8,max(0.10,tipDistance.isFinite ? tipDistance:0.35))
            endDrawing(reason: "Distance changed")
            refreshPreview()
        }
    }
    @Published var tool: DrawingTool = .brush {
        didSet {
            guard tool != oldValue else { return }
            cancelAxisControl();finishTransformMode(confirm:true);modelingPreview=nil;faceSession=nil;sweepSession=nil
            cancelDrawing(reason: "Tool changed; confirmed content retained")
            pathEditing=false;multiSelect=false;multiModifierActive=false;addingAnchor=false;anchorCandidate=nil
            if tool != .select {transformEnabled=false;selectedObjects=[]}
            penRenderer.clearPreview()
            penDirty = true
            refreshPreview()
        }
    }
    @Published private(set) var modelingPreview:BezierPath?
    @Published private(set) var selectedObjects:Set<UUID>=[]
    @Published var objectMultiSelect=false {didSet {
        guard oldValue != objectMultiSelect else {return}
        cancelDrawing(reason:"Object selection mode");cancelTransformPreview();cancelNativeTouch?()
        if !objectMultiSelect {selectedObjects=Set([selectedObjectID].compactMap {$0})}
    }}
    @Published var transformEnabled=false
    @Published var transformKind:TransformKind = .move {didSet {guard oldValue != transformKind else {return};cancelAxisControl(reason:"Transform kind changed");cancelTransformPreview();transformAxis = .free;transformValue=transformKind == .scale ? 1:0;axisValue=transformKind == .scale ? 1:0;status=transformKind == .rotate ? "拖动画布自由旋转；轴按钮支持拖动、左滑和长按":transformKind == .move ? "沿选轴移动，单位米；自由移动可在模式菜单选择":"拖动缩放按钮，显示倍率；不允许零或负倍率"}}
    @Published var transformAxis:TransformAxis = .free {didSet {guard oldValue != transformAxis else {return};cancelAxisControl(reason:"Axis changed");cancelTransformPreview()}}
    @Published var transformSpace:CoordinateSpace = .world {didSet {guard oldValue != transformSpace else {return};cancelDrawing(reason:"Coordinate space changed");cancelAxisControl(reason:"Coordinate space changed");cancelTransformPreview();transformBasis=objectBasis()}}
    @Published var transformValue:Double=0 {didSet {if transformBefore != nil {previewNumericTransform()}}}
    @Published private(set) var axisControlActive=false
    @Published private(set) var axisValue:Double=0
    private struct GizmoDrag {var path:ScreenGizmo;var start:CGPoint;var last:Float;var angle:Float=0;var viewport:CGSize;var orientation:UIInterfaceOrientation}
    private var gizmoDrag:GizmoDrag?
    private var lastAxisUpdate:TimeInterval=0
    @Published private(set) var transformPivot:SIMD3<Float>?
    @Published var presetDirection:PlacementDirection = .horizontal
    @Published var presetAngle:Double=0
    @Published var presetSquare=true
    private var presetPlaneBasis:ObjectFrame?
    private var placementHeading=HorizontalPlacement()
    private var presetFollowsHeading=false
    private var lastHeadingUpdate:TimeInterval=0
    private var modelingAtTouch:BezierPath?
    private var modelingInteraction=false
    private var transformBefore:BezierDocument?
    private var transformTargets:Set<UUID>=[]
    private var transformBasis=matrix_identity_float3x3
    private var transformBasePivot=SIMD3<Float>.zero
    private var transformGesturePivot=SIMD3<Float>.zero
    private var previewDistanceAtTouch:Float=0
    private var extrusionDragDirection=CGPoint(x:0,y:-1)
    @Published private(set) var document = BezierDocument()
    @Published private(set) var selection: PathSelection?
    @Published private(set) var selectedSegment:CurveLocation?
    private var pendingSegment:CurveLocation?
    private var pendingSurfaceID:UUID?
    @Published private(set) var selectedSurfaceID:UUID?
    @Published private(set) var selectedFaceID:Int?
    private var pendingFaceID:Int?
    private var solidCache:[UUID:(BezierPath,SolidDefinition)]=[:]
    private struct FaceSession {var base:SolidDefinition;var id:Int;var distance:Float;var endID:Int {SolidTopology.nextFaceID(base)}}
    private struct SweepSession {var mesh:FillGeometry.Geometry;var source:SolidProfile;var direction:SIMD3<Float>;var distance:Float;let allowsDirectionChange:Bool}
    private var faceSession:FaceSession?,sweepSession:SweepSession?
    @Published private(set) var sweepDirectionChoice:SweepDirection = .normal
    @Published private(set) var editPickMode:PathPickMode = .points
    @Published private(set) var gridWindowOutside=false
    private var lastGridWindowCheck:TimeInterval=0
    private let startupTime=ProcessInfo.processInfo.systemUptime
    private var firstCameraFrame=false,firstNormalPose=false
    @Published private(set) var selectedObjectID: UUID? {
        didSet {if selectedObjectID != oldValue {if transformEnabled {cancelAxisControl(reason:"Selected object changed");cancelTransformPreview();transformAxis = .free};selectedFaceID=nil;selectedSurfaceID=nil;selectionRecency=[];lastActiveNode=nil;selectedSegment=nil}}
    }
    @Published private(set) var selectedNodes: Set<Int> = []
    @Published private(set) var objectMode:ObjectInteractionMode = .object
    var pathEditing:Bool {get {objectMode == .edit} set {switchObjectMode(newValue ? .edit:.object,trigger:"Existing component action")}}

    @Published var multiSelect = false {
        didSet {
            guard multiSelect != oldValue else {return}
            cancelDrawing(reason:"Selection mode changed")
            multiModifierActive=false;cancelNativeTouch?()
            if !multiSelect {collapseSelectionToLast()}else {selectedSegment=nil}
        }
    }
    private var lastActiveNode: PathSelection?
    private var selectionRecency:[PathSelection]=[]
    @Published private(set) var multiModifierActive = false
    @Published private(set) var addingAnchor=false
    @Published private(set) var anchorCandidate:CurveLocation?
    private var anchorTouch:CGPoint?
    private var lastAnchorHitTime:TimeInterval=0
    private var blankTouch:CGPoint?
    private var blankTravel:CGFloat=0
    @Published var showExtrudeHelp = !UserDefaults.standard.bool(forKey:"ARBrush.extrudeHelpDismissed")
    @Published private(set) var gridOpacity:Double = ReferenceAppearance.loadOpacity()
    func setGridOpacity(_ input:Double) {
        let value=ReferenceAppearance.normalized(input)
        guard value != gridOpacity else {return}
        gridOpacity=value // Exactly one Published write; no observer writes itself.
        UserDefaults.standard.set(value,forKey:ReferenceAppearance.opacityKey);penDirty=true
    }
    @Published private(set) var latticeDisplay=LatticeDisplay()
    @Published private(set) var latticeNote:String?
    @Published var showHandles = true
    @Published var showReferenceGrid = true { didSet {penDirty=true} }
    @Published var showSurfaceCurves = true {didSet {penDirty=true}}
    @Published var showTopology = false { didSet { penDirty=true } }
    @Published var snapEnabled = true { didSet { snapState.target=nil; snapReadout=nil } }
    @Published private(set) var snapReadout: String?
    @Published private(set) var fillFeedback: String?
    private var snapState = SnapState()
    private var referenceGrid: ReferenceGrid?
    @Published private(set) var calibrationVisible=false
    @Published private(set) var calibrationStep:CalibrationStep = .floor
    @Published private(set) var referenceCalibrated=false
    @Published private(set) var stableGroundAvailable=false
    @Published private(set) var stableWallAvailable=false
    @Published private(set) var floorObservationLabel="手动地面高度，相对 AR 会话原点；不是扫描结果"
    private var planeStability=PlaneStability()
    private var lastPlaneObservation:TimeInterval=0
    private var calibrationBase:ReferenceGrid?
    var calibrationPreview:ReferenceGrid? {calibrationBase?.adjusted(height:gridHeight,yawDegrees:gridYaw)}
    private var displayedGrid:ReferenceGrid? {calibrationPreview ?? (showReferenceGrid ? referenceGrid:nil)}
    private var displayedGridOpacity:Float {Float(calibrationPreview != nil && gridOpacity==0 ? 0.35:gridOpacity)}
    @Published private(set) var gridPinned=false
    @Published var gridYaw:Double=0 {didSet {if calibrationVisible {penDirty=true}}}
    @Published var gridHeight:Double=0 {didSet {if calibrationVisible {penDirty=true}}}
    private var propertyBefore: BezierDocument?
    private var editReference: SIMD3<Float>?
    private var objectPivot: (UUID,SIMD3<Float>)?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    private lazy var penRenderer = PenRenderer(view: arView)
    private enum Edit {
        case pen(BezierDocument, BezierDocument, String)
        case stroke(Stroke)
        case eraseStroke(Stroke, index: Int)
    }
    private var transformOperationStart:BezierDocument?
    private var transformSteps:[Edit]=[],transformRedoSteps:[Edit]=[]
    private var history: [Edit] = []
    private var future: [Edit] = []
    private var activeTool: DrawingTool = .brush
    private var editBefore: BezierDocument?
    private var editing = false
    private var interactionCommitted = false
    private struct PenContact {
        var candidate:PenCandidate?
        var viewport:CGSize
        var orientation:UIInterfaceOrientation
        var planeNormal:SIMD3<Float>?
        var handleOrigin:CGPoint?
        var draggedHandle=false
        var lastCamera:SIMD3<Float>?
    }
    private var penGesture=CenterPenGesture()
    private var penContact:PenContact?
    private var candidateWorld: SIMD3<Float>?
    private var candidateBeforeTouch: SIMD3<Float>?
    var liveTouchLocation: (() -> CGPoint?)?
    var cancelNativeTouch: (() -> Void)?
    private var touchStartFixed: CGPoint?
    private var cursorStartFixed: CGPoint?
    private var cursorScreenStart: CGPoint?
    private var gestureDepth: Float?
    private var heldDepthPoint: SIMD3<Float>?
    private var depthBoundaryActive = false
    private var penDirty = true
    private var penElapsed: TimeInterval = 0
    private var lastEditTime: TimeInterval = 0
    private var finishingTouch = false

    @Published private(set) var depthReadout = "起始深度 0.35 m"
    private var input: ScreenDepthInput?
    private var touchStart: CGPoint?
    private var touchCurrent: CGPoint?
    private var strokeViewport: CGSize?
    private var strokeOrientation: UIInterfaceOrientation?
    private var lastCameraPosition: SIMD3<Float>?
    private var finalTarget: SIMD3<Float>?
    private var lastInputLog: TimeInterval = 0
    private var lastDepthDisplay: TimeInterval = 0

    let supportsOcclusion = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    @Published private(set) var isTouching = false {
        didSet {
            guard isTouching != oldValue else { return }
            diagnostic("Touch \(isTouching ? "began" : "ended"); blocked=\(blockedUntilRelease), totalPoints=\(totalPoints)")
            if !isTouching { finishStroke(); blockedUntilRelease = false }
            else if !oldValue { status = nil; lastPipelineState = nil }
        }
    }

    private static let maxTotalPoints = 20_000
    private static let maxStrokes = 128
    private struct Stroke {
        let anchor: AnchorEntity
        let model: ModelEntity
        let color: UIColor
        let radius: Float
        var pointCount: Int
        var retainedPoints: [SIMD3<Float>] = []
    }
    private var strokes: [Stroke] = []
    private var eraserStart: CGPoint?
    private var path = StrokePath()
    private let logger = Logger(subsystem: "com.ruoyu50.ARBrush", category: "Drawing")
    private var lastPipelineState: String?
    private var loggedFirstUpdate = false
    private var interfaceSnapshotCaptured = false
    private let diagnosticsEnabled = ProcessInfo.processInfo.environment["ARBRUSH_DRAWING_DIAGNOSTICS"] == "1"
    private let drawingCheckEnabled = ProcessInfo.processInfo.environment["ARBRUSH_DRAWING_SELF_CHECK"] == "1"
    private var drawingCheckStarted = false
    private var runningDrawingCheck = false
    private var diagnosticLines: [String] = []
    private var currentIndex: Int?
    private var totalPoints = 0
    private var dirty = false
    private var elapsed: TimeInterval = 0
    private var blockedUntilRelease = false
    private var materials: [UIColor: (vivid:PhysicallyBasedMaterial,lit:SimpleMaterial)] = [:]
    private let whiteBrushMaterial=SimpleMaterial(color:.lightGray,roughness:0.65,isMetallic:false)
    private let dotMesh = MeshResource.generateSphere(radius: StrokePath.radius)
    private var updates: Cancellable?
    private var interruptionObserver: Cancellable?
    private var sessionActive = true
    private var sessionInterrupted = false
    private var recovering = false
    private var recoveryEpoch: TimeInterval = 0
    private var lastResumeAttempt: TimeInterval = 0
    private var cursorStateLog: String?
    private var waitingForPose = false
    private let previewAnchor = AnchorEntity(world: .zero)
    private var preview: ModelEntity!
    private var brushCanvasCenter:CGPoint {CGPoint(x:arView.bounds.midX,y:arView.bounds.midY)}
    private var brushTraceTimes:[String:TimeInterval]=[:]
    private var brushTraceLines:[String]=[]
    private var brushTraceID=0
    private struct BrushContact {
        let start:CGPoint
        let baseOffset:SIMD2<Float>
        var drawing=false
    }
    private var brushContact:BrushContact?
    private var brushOffset=SIMD2<Float>.zero
    private let brushCenterDot=UIView(frame:CGRect(x:0,y:0,width:7,height:7))
    private let brushReferenceCursor=UIView(frame:CGRect(x:0,y:0,width:24,height:24))
    private let brushEdgeCursor=UILabel(frame:CGRect(x:0,y:0,width:22,height:22))
    private let screenCursor = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
    private var loggedFilteredPoint = false

    override init() {
        super.init()
        arView.session.delegateQueue = .main
        arView.session.delegate = self
        preview = ModelEntity(mesh: dotMesh, materials: [UnlitMaterial(color: .white)])
        preview.scale = SIMD3(repeating: 0.5)
        preview.isEnabled = false; screenCursor.isHidden = true
        previewAnchor.addChild(preview)
        arView.scene.addAnchor(previewAnchor)
        screenCursor.isUserInteractionEnabled = false
        screenCursor.layer.cornerRadius = 8
        screenCursor.layer.borderWidth = 1.5
        screenCursor.layer.borderColor = UIColor.white.cgColor
        screenCursor.isHidden = true
        arView.addSubview(screenCursor)
        brushReferenceCursor.isUserInteractionEnabled=false
        brushReferenceCursor.layer.cornerRadius=12
        brushReferenceCursor.layer.borderWidth=1
        brushReferenceCursor.layer.borderColor=UIColor.white.withAlphaComponent(0.85).cgColor
        brushReferenceCursor.isHidden=true
        arView.addSubview(brushReferenceCursor)
        brushCenterDot.isUserInteractionEnabled=false
        brushCenterDot.backgroundColor = .systemCyan
        brushCenterDot.layer.cornerRadius=3.5
        brushCenterDot.isHidden=true
        arView.addSubview(brushCenterDot)
        brushEdgeCursor.isUserInteractionEnabled=false
        brushEdgeCursor.text="➤"
        brushEdgeCursor.textColor = .systemCyan
        brushEdgeCursor.textAlignment = .center
        brushEdgeCursor.isHidden=true
        arView.addSubview(brushEdgeCursor)
        interruptionObserver = Publishers.Merge(
            NotificationCenter.default.publisher(for:UIApplication.willResignActiveNotification).map {_ in false},
            NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification).map {_ in true})
            .sink { [weak self] active in self?.setSessionActive(active) }
        arView.automaticallyConfigureSession = false
        arView.debugOptions = []
        configureSession()
        _ = penRenderer
        updates = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.update(deltaTime: event.deltaTime)
        }
    }

    func setSessionActive(_ active: Bool) {
        let changed = sessionActive != active
        sessionActive=active
        if active {
            if changed || sessionInterrupted {
                sessionInterrupted=false
                recovering=true;recoveryEpoch=ProcessInfo.processInfo.systemUptime
                lastResumeAttempt=recoveryEpoch
                status="正在恢复空间追踪，请缓慢扫描周围"
                diagnostic("LIFECYCLE resume: stale interruption cleared; tool=\(tool.rawValue), touch=\(isTouching)")
                configureSession() // No resetTracking, anchor removal or scene recreation.
            }
            refreshPreview()
        } else {
            endDrawing(reason:"App inactive")
            endAppearanceEdit()
            cancelAxisControl();cancelTransformPreview()
            multiModifierActive=false;cancelNativeTouch?()
            blockedUntilRelease=false;input=nil;touchStart=nil;touchCurrent=nil
            if changed {diagnostic("LIFECYCLE paused; confirmed objects retained")}
            preview.isEnabled=false;screenCursor.isHidden=true
            arView.session.pause()
        }
    }

    private func recoverSessionIfNeeded() {
        guard sessionActive,recovering || sessionInterrupted else {return}
        let now=ProcessInfo.processInfo.systemUptime
        if let frame=arView.session.currentFrame,now-frame.timestamp<0.25,frame.timestamp>=recoveryEpoch,
           case .normal=frame.camera.trackingState {
            sessionInterrupted=false;recovering=false
            if !arView.scene.anchors.contains(where:{$0===previewAnchor}) {arView.scene.addAnchor(previewAnchor)}
            if preview.parent !== previewAnchor {previewAnchor.addChild(preview)}
            if screenCursor.superview !== arView {arView.addSubview(screenCursor)}
            status=nil
            diagnostic("LIFECYCLE recovered: fresh normal pose; cursor anchor attached, tool=\(tool.rawValue)")
        } else if now-lastResumeAttempt>=2 {
            lastResumeAttempt=now
            sessionInterrupted=false
            configureSession()
            diagnostic("LIFECYCLE waiting: retry session without reset; touch=\(isTouching)")
        }
    }

    func beginDrawing(at touch: CGPoint? = nil) {
        if tool == .brush,let touch,modelingPreview==nil {
            guard !virtualViewActive,!controlMenuPresented,!isTouching,sessionActive,!calibrationVisible else {
                traceBrushInput("begin","rejected: inactive, busy, virtual view, calibration, or menu");return
            }
            beginBrushContact(at:touch)
            return
        }
        if virtualViewActive,tool != .select {status="虚拟视角仅用于选择与变换；创作请返回 AR";return}
        guard !controlMenuPresented,!isTouching, sessionActive,!calibrationVisible else { return }
        guard !sessionInterrupted || virtualViewActive else {return}
        if tool == .eraser {
            eraserStart=touch
            return
        }
        if transformEnabled,tool == .select,let touch,let hit=GizmoGeometry.hit(gizmoDisplay,point:touch) {
            beginAxisControl(hit.axis,selectButton:false)
            if axisControlActive {gizmoDrag=GizmoDrag(path:hit,start:touch,last:hit.nearest(touch).phase,viewport:arView.bounds.size,orientation:arView.window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .unknown);traceInteraction("GIZMO began axis=\(hit.axis.rawValue), kind=\(transformKind.rawValue)")}
            return
        }
        if transformEnabled,tool == .select,transformKind == .rotate,let touch {
            beginFreeTurn(at:touch)
            return
        }
        blankTouch=nil;blankTravel=0;pendingSegment=nil;pendingSurfaceID=nil;pendingFaceID=nil
        if addingAnchor,let touch {anchorTouch=touch;updateAnchorCandidate(at:touch,force:true);return}
        if tool == .pen,modelingPreview==nil {beginPenContact(at:touch ?? CGPoint(x:arView.bounds.midX,y:arView.bounds.midY));return}
        activeTool = tool
        interactionCommitted = false
        editing = false
        lastEditTime = 0
        candidateBeforeTouch = candidateWorld
        cursorScreenStart = nil
        gestureDepth = nil
        heldDepthPoint = nil
        depthBoundaryActive = false
        modelingInteraction=modelingPreview != nil
        modelingAtTouch=modelingPreview
        if let pending=modelingPreview {
            if case .loft=pending.construction {status="放样请使用参数面板调整";return}
            previewDistanceAtTouch=Float(extrusionValue)
            let center=modelingCenter(pending)
            if isExtrusionPreview,let touch,let guide=extrusionGuide {
                guard hypot(touch.x-guide.1.x,touch.y-guide.1.y)<48 else {status="拖动黄色高度手柄，或使用下方高度滑块";return}
                let dx=guide.1.x-guide.0.x,dy=guide.1.y-guide.0.y,length=max(1,hypot(dx,dy))
                extrusionDragDirection=CGPoint(x:dx/length,y:dy/length)
            }
            guard let screen=projectWorld(center) else {status="操作中心不在视野内，可使用精确输入";return}
            cursorScreenStart=screen;gestureDepth=cameraDistance(to:center);heldDepthPoint=center;editReference=center
        } else if tool == .select {
            if transformEnabled,transformKind == .scale {status="按住圆形轴按钮上下拖动";return}
            if transformEnabled,!transformAllowed {status=transformRestriction;return}
            if !pathEditing && !transformEnabled {
                guard let touch, let object = hitObject(at: touch) else {blankTouch=touch;return}
                if objectMultiSelect {toggleObject(object);penDirty=true;return}
                selectedObjects=[object]
                if object != selectedObjectID {
                    selectedObjectID=object;selection=nil;selectedNodes=[];penDirty=true
                }
                return
            } else if pathEditing {
                guard let touch else {return}
                guard availablePickModes.contains(editPickMode) else {return}
                guard editPickMode == .points else {
                    blankTouch=touch
                    if editPickMode == .segments {pendingSegment=hitSegment(at:touch)}
                    else {pendingSurfaceID=hitSelectedSurface(at:touch)}
                    return
                }
                guard let hit=hitControl(at:touch) else {blankTouch=touch;return}
                if multiSelect,hit.part == .anchor {selectAnchorIndex(hit.node,additive:true);return}
                selectedSurfaceID=nil;selectedFaceID=nil
                selectedSegment=nil
                selection=hit;rememberSelection(hit)
                if !multiSelect && !multiModifierActive || hit.part != .anchor || !selectedNodes.contains(hit.node) {selectedNodes=[hit.node]}
            }
            let reference=transformEnabled ? selectionCenter():selectedReference
            guard let point = reference, let screen = projectWorld(point) else {
                status = "点击选择对象，再按需编辑路径"; return
            }
            editReference=point
            if transformEnabled {
                transformGesturePivot=point;transformBasePivot=point;transformPivot=point;transformBasis=objectBasis();transformTargets=effectiveObjectIDs
            }
            cursorScreenStart = screen
            gestureDepth = cameraDistance(to: point)
            heldDepthPoint = point
            editBefore = document
        }
        loggedFilteredPoint = false
        lastInputLog = 0
        touchStart = touch
        touchCurrent = touch
        if let window = arView.window {
            let fixed = window.screen.fixedCoordinateSpace
            touchStartFixed = touch.map { arView.convert($0, to: fixed) }
            let base = cursorScreenStart ?? CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            cursorStartFixed = arView.convert(base, to: fixed)
        }
        strokeViewport = arView.bounds.size
        strokeOrientation = arView.window?.windowScene?.effectiveGeometry.interfaceOrientation
        input = nil
        lastCameraPosition = nil
        finalTarget = nil
        isTouching = true
        diagnostic("INPUT down at \(String(describing: touch)); viewport=\(arView.bounds.size)")
        if let point = latestTipPoint(showFeedback: true) {
            liveSample(point)
            renderPen(force: true)
            diagnostic("Press-time sample: stroke=\(currentIndex != nil), points=\(path.points.count)")
        }
    }

    func moveDrawing(to touch: CGPoint) {
        if brushContact != nil {
            touchCurrent=touch
            sampleBrushContact()
            return
        }
        if freeTurn != nil {sampleFreeFingers(touch,second:nil);return}
        if let start=eraserStart {
            if hypot(touch.x-start.x,touch.y-start.y)>12 {eraserStart=nil}
            return
        }
        if gizmoDrag != nil {updateGizmo(touch,force:false);return}
        if penContact != nil {touchCurrent=touch;_ = updatePenContact();return}
        if anchorTouch != nil {updateAnchorCandidate(at:touch);return}
        if let start=blankTouch {blankTravel=max(blankTravel,hypot(touch.x-start.x,touch.y-start.y));return}
        guard isTouching, !blockedUntilRelease else { return }
        touchCurrent = touch
        if let point = latestTipPoint(showFeedback: true) { liveSample(point) }
    }

    func releaseDrawing(at touch: CGPoint) {
        diagnostic("INPUT release at \(touch)")
        if brushContact != nil {releaseBrushContact(at:touch);return}
        if let turn=freeTurn {
            if turn.phoneStart != nil {samplePhoneRotation()}
            else if !freeTurnIsValid(turn) {endFreeTurn(commit:false)}
            endFreeTurn(commit:true)
            return
        }
        if tool == .eraser {
            let start=eraserStart
            eraserStart=nil
            if let start,hypot(touch.x-start.x,touch.y-start.y)<=12 {eraseStroke(at:touch)}
            return
        }
        if gizmoDrag != nil {updateGizmo(touch,force:true);gizmoDrag=nil;endAxisControl(commit:true);return}
        if penContact != nil {touchCurrent=touch;releasePenContact();return}
        if anchorTouch != nil {
            updateAnchorCandidate(at:touch,force:true);anchorTouch=nil
            if let candidate=anchorCandidate {insertPathAnchor(segment:candidate.segment,t:candidate.t)} else {status="请点选高亮路径上的位置"}
            return
        }
        if let start=blankTouch {
            let segment=pendingSegment,surface=pendingSurfaceID,face=pendingFaceID;blankTouch=nil;pendingSegment=nil;pendingSurfaceID=nil;pendingFaceID=nil
            if max(blankTravel,hypot(touch.x-start.x,touch.y-start.y))<=8 {
                if let surface {selectSurface(surface,faceID:face)}else if let segment {selectSegment(segment)}else {clearCanvasSelection()}
            }
            return
        }
        finishingTouch = true
        moveDrawing(to: touch) // Include the actual final touch position before finalizing.
        finishingTouch = false
        if isTouching,modelingInteraction {interactionCommitted=true}
        if isTouching,!modelingInteraction, activeTool == .select, let before = editBefore {
            if transformEnabled {objectPivot=nil}
            if editing,pathEditing,let target=snapState.target,target.closure,target.pathID==selectedObjectID,
               let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}) {
                var closed=document
                if closed.paths[i].closeMergingEndpoints(),validDocument(closed) {
                    document=closed
                    selection=PathSelection(pathID:document.paths[i].id,node:0,part:.anchor);selectedNodes=[0]
                    if let selection {rememberSelection(selection)}
                    diagnostic("EDIT_CLOSE confirmed: closed=\(document.paths[i].closed), anchors=\(document.paths[i].nodes.count), seam=\(document.paths[i].nodes[0].kind.rawValue)")
                    status="路径已闭合；仅接缝切线按点类型更新"
                } else {document=before;status="闭合超出路径限制，已还原本次端点移动"}
            }
            if before != document {
                let edit=Edit.pen(before,document,transformEnabled ? "对象变换":"移动点或控制柄")
                if transformEnabled {appendTransformStep(edit)}else {push(edit)}
            }
            editBefore = nil
            interactionCommitted = true
        }
        endDrawing(reason: "INPUT release")
        renderPen(force: true)
    }

    func cancelDrawing(reason: String) {
        diagnostic("INPUT cancel: \(reason)")
        if brushContact != nil {traceBrushInput("release","cancel: "+reason)}
        eraserStart=nil
        if gizmoDrag != nil {gizmoDrag=nil;endAxisControl(commit:false);traceInteraction("GIZMO cancelled reason=\(reason)")}
        penGesture.cancel();pendingSurfaceID=nil;pendingFaceID=nil
        multiModifierActive=false;anchorTouch=nil;anchorCandidate=nil;blankTouch=nil;pendingSegment=nil
        if penContact != nil {cancelPenContact();return}
        endDrawing(reason: reason)
    }

    func endDrawing(reason: String) {
        brushContact=nil
        penGesture.cancel();eraserStart=nil
        endFreeTurn(commit:false)
        if penContact != nil {cancelPenContact();return}
        guard isTouching else { return }
        diagnostic("End drawing: \(reason)")
        if modelingInteraction,!interactionCommitted {modelingPreview=modelingAtTouch;penDirty=true}
        if let before = editBefore {
            if let id=selectedObjectID,let reference=editReference {objectPivot=(id,reference)}
            document = before
            editBefore = nil
            penDirty = true
        }
        if activeTool != .brush, !interactionCommitted { candidateWorld = candidateBeforeTouch }
        isTouching = false
        modelingInteraction=false;modelingAtTouch=nil
        snapState.target=nil;snapReadout=nil
        penRenderer.clearPreview()
        renderPen(force: true)
        refreshPreview()
        if diagnosticsEnabled { captureTouchSnapshot("touch-ended") }
    }

    nonisolated func sessionWasInterrupted(_ session: ARSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.sessionInterrupted = true
            self.recovering=true;self.recoveryEpoch=ProcessInfo.processInfo.systemUptime;self.lastResumeAttempt=self.recoveryEpoch
            self.diagnostic("LIFECYCLE AR interrupted; active=\(self.sessionActive)")
            self.multiModifierActive=false;self.cancelNativeTouch?()
            self.endDrawing(reason: "AR session interrupted");self.cancelAxisControl();self.cancelTransformPreview()
            self.preview.isEnabled = false; self.screenCursor.isHidden = true
            self.status = "正在恢复空间追踪，请缓慢扫描周围"
        }
    }

    nonisolated func sessionInterruptionEnded(_ session: ARSession) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.sessionInterrupted = false
            self.diagnostic("LIFECYCLE AR interruption ended; active=\(self.sessionActive)")
            if self.sessionActive { self.recovering=true;self.configureSession() }
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        let description = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.recovering=true
            self?.recoveryEpoch=ProcessInfo.processInfo.systemUptime
            self?.lastResumeAttempt=ProcessInfo.processInfo.systemUptime
            self?.cancelNativeTouch?()
            self?.endDrawing(reason: "AR session failed")
            self?.preview.isEnabled = false; self?.screenCursor.isHidden = true
            self?.status = "相机运行失败，请返回应用重试"
            self?.diagnostic("AR session failed: \(description)")
        }
    }

    private func latestTipPoint(showFeedback: Bool) -> SIMD3<Float>? {

        if virtualViewActive {return virtualTip()}
        if penContact != nil {return updatePenContact()}
        if tool == .pen,modelingPreview==nil {return penCenterPoint()}
        guard sessionActive, !sessionInterrupted, let scene = arView.window?.windowScene else {
            if isTouching { abortInput("相机画布不可用，请重新落笔") }
            return nil
        }
        guard let frame = arView.session.currentFrame,
              ProcessInfo.processInfo.systemUptime - frame.timestamp < 0.25 else {
            if isTouching { abortInput("相机姿态已失效，请重新落笔") }
            else {
                if !waitingForPose {diagnostic("CURSOR waiting for fresh pose");waitingForPose=true}
                if status != "正在恢复空间追踪，请缓慢扫描周围" {status="正在恢复空间追踪，请缓慢扫描周围"}
            }
            return nil
        }
        guard case .normal = frame.camera.trackingState else {
            if isTouching { abortInput("追踪不稳定，请扫描环境后重新落笔") }
            else {
                if !waitingForPose {diagnostic("CURSOR waiting for normal tracking");waitingForPose=true}
                if status != "正在恢复空间追踪，请缓慢扫描周围" {status="正在恢复空间追踪，请缓慢扫描周围"}
            }
            preview.isEnabled = false; screenCursor.isHidden = true
            return nil
        }
        if waitingForPose {
            waitingForPose=false
            if status == "正在恢复空间追踪，请缓慢扫描周围" {status=nil}
            diagnostic("CURSOR usable pose restored")
        }
        let viewport = arView.bounds.size
        guard viewport.width > 0, viewport.height > 0 else {
            if isTouching { abortInput("画布大小无效，请重新落笔") }
            return nil
        }
        let orientation = scene.effectiveGeometry.interfaceOrientation
        if isTouching,(strokeViewport != viewport || strokeOrientation != orientation) {
            // Keep the gesture in the screen's fixed coordinate space across interface rotation.
            strokeViewport = viewport; strokeOrientation = orientation
            diagnostic("INPUT viewport/orientation changed; gesture continued without angle gate")
        }
        if isTouching, let current = liveTouchLocation?() { touchCurrent = current }
        let camera = frame.camera.transform
        let position = camera.columns.3.xyz
        if isTouching {
            guard !blockedUntilRelease else { return nil }
            guard RawTracking.usable(position, after: lastCameraPosition) else {
                abortInput("相机追踪跳变，请重新落笔"); return nil
            }
            lastCameraPosition = position
            if input == nil, let held = heldDepthPoint {
                let distance = simd_distance(held, position)
                if !ScreenDepthInput.cameraDistanceRange.contains(distance) {
                    let message = distance < 0.10 ? "已到最近绘制距离，向后移动手机继续" : "离候选点太远，靠近后继续"
                    if !depthBoundaryActive {
                        diagnostic("DEPTH boundary tool=\(activeTool.rawValue), start=\(gestureDepth ?? Float(tipDistance)), net=0, cameraDistance=\(distance), range=0.10...8, held=true")
                    }
                    depthBoundaryActive = true; if status != message {status = message}
                    guard simd_dot(held-position,-camera.columns.2.xyz)>0 else {
                        status="候选点在身后，转动手机找回";finalTarget=nil;screenCursor.isHidden=true;return nil
                    }
                    finalTarget = held; preview.position = held
                    if let screen = projectWorld(held) { screenCursor.center=screen; screenCursor.isHidden=false }
                    return held
                }
                if depthBoundaryActive {
                    gestureDepth=distance
                    if let screen=projectWorld(held), let window=arView.window {
                        cursorStartFixed=arView.convert(screen,to:window.screen.fixedCoordinateSpace)
                        if let touch=touchCurrent { touchStartFixed=arView.convert(touch,to:window.screen.fixedCoordinateSpace) }
                    }
                    diagnostic("DEPTH resumed tool=\(activeTool.rawValue), cameraDistance=\(distance)")
                    depthBoundaryActive=false; status=nil
                }
            }
            if input == nil {
                input = ScreenDepthInput(camera: camera, depth: gestureDepth ?? Float(tipDistance))
                diagnostic("DEPTH baseline tool=\(activeTool.rawValue), start=\(input!.initialDepth), net=0, relative=\(input!.initialDepth), range=0.10...8, inherited=\(heldDepthPoint != nil)")
            }
        }
        let model = input ?? ScreenDepthInput(camera: camera, depth: Float(tipDistance))
        if !isTouching, let world = (modelingPreview.map(modelingCenter) ?? (transformEnabled ? selectionCenter():nil) ?? (tool == .select ? selectedReference : nil)) {
            if let screen = projectWorld(world) {
                preview.position=world;preview.isEnabled=true;screenCursor.center=screen;screenCursor.isHidden=false
                if status == "目标在视野外，中心为待机光标；转动手机找回目标" {status=nil}
                return world
            }
            if status != "目标在视野外，中心为待机光标；转动手机找回目标" {status="目标在视野外，中心为待机光标；转动手机找回目标"}
            // Fall through to a real center-ray standby tip; never relocate the saved candidate/selection.
        }
        let base = isTouching ? (cursorScreenStart ?? CGPoint(x:viewport.width/2,y:viewport.height/2)) : CGPoint(x:viewport.width/2,y:viewport.height/2)
        let center = SIMD2<Float>(Float(base.x), Float(base.y))
        let target: SIMD2<Float>
        if isTouching, let start = touchStartFixed, let base = cursorStartFixed,
           let current = touchCurrent, let window = arView.window {
            let fixed = window.screen.fixedCoordinateSpace
            let now = arView.convert(current, to: fixed)
            let fixedTarget = CGPoint(x: base.x + now.x - start.x, y: base.y + now.y - start.y)
            let local = arView.convert(fixedTarget, from: fixed)
            target = SIMD2(Float(local.x), Float(local.y))
        } else { target = center }
        guard target.x >= 0, target.y >= 0, target.x <= Float(viewport.width), target.y <= Float(viewport.height) else {
            if isTouching { abortInput("笔尖到达屏幕边界，请重新落笔") }
            return nil
        }
        let view = frame.camera.viewMatrix(for: orientation)
        let projection = frame.camera.projectionMatrix(for: orientation, viewportSize: viewport, zNear: 0.01, zFar: 20)
        guard let ray = ScreenProjection.ray(screen: target, viewport: SIMD2(Float(viewport.width), Float(viewport.height)),
                                             inverseProjection: simd_inverse(projection), inverseView: simd_inverse(view)),
              let tip = model.tip(cameraPosition: position, rayOrigin: position, rayDirection: ray) else {
            if isTouching { abortInput("无法定位笔尖，请让目标回到相机前方") }
            preview.isEnabled = false; screenCursor.isHidden = true
            return nil
        }
        let located = isTouching ? snappedPoint(tip.world) : tip.world
        if isTouching {
            finalTarget = located
            if frame.timestamp - lastInputLog >= 0.25 {
                lastInputLog = frame.timestamp
                diagnostic("INPUT sample xy=\(target), netForward=\(model.displacement(position)), inputDepth=\(tip.depth), cameraDistance=\(tip.cameraDistance), world=\(tip.world), stored=\(path.points.count)")
            }
        }
        preview.position = located
        preview.isEnabled = true
        screenCursor.layer.borderColor = (tool == .pen ? UIColor.systemYellow : (tool == .select ? UIColor.systemGreen : UIColor.white)).cgColor
        screenCursor.center = frame.camera.projectPoint(located, orientation: orientation, viewportSize: viewport)
        screenCursor.isHidden = false
        if !isTouching || frame.timestamp - lastDepthDisplay >= 0.1 {
            lastDepthDisplay = frame.timestamp
            let text = isTouching
                ? L10n.format("前后净移 %+.2f m · 距相机 %.2f m",Double(model.displacement(position)),Double(tip.cameraDistance))
                : L10n.format("起始深度 %.2f m",tipDistance)
            if depthReadout != text { depthReadout = text }
        }
        return located
    }

    private func abortInput(_ message: String) {
        // Do not append an invalid target or reconnect automatically after interruption.
        finalTarget = nil
        endDrawing(reason: message)
        preview.isEnabled = false; screenCursor.isHidden = true
        status = message
    }

    private func freshBrushFrame()->ARFrame? {
        guard sessionActive,!sessionInterrupted,!recovering,let frame=arView.session.currentFrame,
              case .normal=frame.camera.trackingState,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25 else {return nil}
        return frame
    }

    private func brushInput(for frame:ARFrame)->BrushTipInput? {
        guard let scene=arView.window?.windowScene else {return nil}
        let orientation=scene.effectiveGeometry.interfaceOrientation
        let size=arView.bounds.size
        let viewport=SIMD2(Float(size.width),Float(size.height))
        let view=frame.camera.viewMatrix(for:orientation)
        let viewToWorld=simd_inverse(view)
        let projection=frame.camera.projectionMatrix(for:orientation,viewportSize:size,zNear:0.01,zFar:20)
        let inverseProjection=simd_inverse(projection)
        let screen=brushCanvasCenter
        guard let ray=ScreenProjection.ray(screen:SIMD2(Float(screen.x),Float(screen.y)),viewport:viewport,
                                           inverseProjection:inverseProjection,inverseView:viewToWorld) else {return nil}
        let distance=Float(min(8,max(0.10,tipDistance.isFinite ? tipDistance:0.35)))
        let origin=frame.camera.transform.columns.3.xyz
        let center=origin+ray*distance
        let depth = -(view*SIMD4(center,1)).z
        guard let plane=BrushTipInput.screenPlane(depth:depth,viewport:viewport,inverseProjection:inverseProjection,viewToWorld:viewToWorld)
        else {return nil}
        return BrushTipInput(center:center,right:plane.right,up:plane.up,metersPerPoint:plane.scale)
    }

    func traceBrushInput(_ stage:String,_ detail:String) {
        let now=ProcessInfo.processInfo.systemUptime
        let key=stage+" "+detail.components(separatedBy:":").first!
        if let last=brushTraceTimes[key],now-last<0.5 {return}
        if brushTraceTimes.count>=32 {brushTraceTimes.removeAll(keepingCapacity:true)}
        brushTraceTimes[key]=now
        let line="BrushTrace id=\(brushTraceID) \(stage) \(detail)"
        logger.notice("\(line, privacy: .public)")
        brushTraceLines.append(line)
        if brushTraceLines.count>64 {brushTraceLines.removeFirst()}
        try? FileManager.default.createDirectory(at:drawingCheckDirectory,withIntermediateDirectories:true)
        try? brushTraceLines.joined(separator:"\n").write(to:drawingCheckDirectory.appendingPathComponent("brush-touch.txt"),atomically:true,encoding:.utf8)
    }

    private func beginBrushContact(at touch:CGPoint) {
        guard brushContact==nil else {return}
        brushTraceID+=1
        brushTraceTimes.removeAll(keepingCapacity:true)
        brushContact=BrushContact(start:touch,baseOffset:brushOffset)
        touchCurrent=touch
        strokeViewport=arView.bounds.size
        strokeOrientation=arView.window?.windowScene?.effectiveGeometry.interfaceOrientation
        traceBrushInput("state","pending: threshold=\(BrushDrag.threshold)pt center=\(brushCanvasCenter) samples=0")
    }

    private func sampleBrushContact() {
        guard var contact=brushContact,!blockedUntilRelease else {return}
        let current=touchCurrent ?? contact.start
        let delta=SIMD2(Float(current.x-contact.start.x),Float(current.y-contact.start.y))
        guard let dragOffset=BrushDrag.offset(delta:delta,drawing:contact.drawing) else {return}
        let offset=contact.baseOffset+dragOffset
        guard let frame=freshBrushFrame(),strokeViewport==arView.bounds.size,
              strokeOrientation==arView.window?.windowScene?.effectiveGeometry.interfaceOrientation,
              RawTracking.usable(frame.camera.transform.columns.3.xyz,after:lastCameraPosition),
              let input=brushInput(for:frame) else {
            traceBrushInput("tip","rejected: tracking jump, changed viewport or stale pose")
            abortInput("追踪不可用，保留当前笔尖")
            return
        }
        let point=input.point(offset:offset)
        let camera=frame.camera.transform.columns.3.xyz
        lastCameraPosition=camera
        guard point.isFiniteVector,ScreenDepthInput.cameraDistanceRange.contains(simd_distance(point,camera)) else {
            traceBrushInput("tip","rejected: distance limit or nonfinite point")
            status="笔尖不在可绘制范围"
            return
        }
        if !contact.drawing {
            contact.drawing=true
            brushContact=contact
            activeTool = .brush
            loggedFilteredPoint=false
            isTouching=true
            traceBrushInput("state","drawing: travel=\(simd_length(delta))pt center=\(brushCanvasCenter) tip=\(point) samples=0")
        }
        if status=="笔尖不在可绘制范围" {status=nil}
        brushOffset=offset;finalTarget=point
        showBrushTip(point,offset:offset,frame:frame)
        if frame.timestamp-lastDepthDisplay>=0.1 {
            lastDepthDisplay=frame.timestamp
            depthReadout=L10n.format("起始深度 %.2f m",tipDistance)
        }
        sample(point)
        traceBrushInput("tip","updated: center=\(brushCanvasCenter) offset=\(offset) tip=\(point) samples=\(path.points.count)")
    }

    private func brushCanvasRect()->CGRect {
        let frames=hudFrames.mapValues {arView.convert($0,from:nil)}
        return UsableCanvas.rect(bounds:arView.bounds.inset(by:arView.safeAreaInsets),top:frames["top"],bottom:frames["bottom"],rail:frames["rail"])
    }

    private func showBrushTip(_ world:SIMD3<Float>,offset:SIMD2<Float>,frame:ARFrame) {
        preview.isEnabled=false
        screenCursor.isHidden=true;brushEdgeCursor.isHidden=true
        brushCenterDot.isHidden=true
        if offset == .zero {
            brushCenterDot.center=brushCanvasCenter
            brushCenterDot.isHidden=false
            return
        }
        guard let scene=arView.window?.windowScene else {return}
        let projected=frame.camera.projectPoint(world,orientation:scene.effectiveGeometry.interfaceOrientation,viewportSize:arView.bounds.size)
        if projected.x.isFinite,projected.y.isFinite,arView.bounds.contains(projected) {
            brushCenterDot.center=projected
            brushCenterDot.isHidden=false
            return
        }
        let local=(frame.camera.viewMatrix(for:scene.effectiveGeometry.interfaceOrientation)*SIMD4(world,1)).xyz
        var direction=CGPoint(x:CGFloat(local.x),y:CGFloat(-local.y))
        if hypot(direction.x,direction.y)<0.0001 {direction=CGPoint(x:0,y:1)}
        let edge=brushCanvasRect().insetBy(dx:14,dy:14)
        guard edge.width>0,edge.height>0 else {return}
        let factor=min(edge.width/2/max(abs(direction.x),0.00001),edge.height/2/max(abs(direction.y),0.00001))
        brushEdgeCursor.center=CGPoint(x:edge.midX+factor*direction.x,y:edge.midY+factor*direction.y)
        brushEdgeCursor.transform=CGAffineTransform(rotationAngle:atan2(direction.y,direction.x))
        brushEdgeCursor.isHidden=false
    }

    private func releaseBrushContact(at touch:CGPoint) {
        guard let contact=brushContact else {return}
        if contact.drawing {
            touchCurrent=touch
            sampleBrushContact()
        }
        traceBrushInput("state","ended: drawing=\(contact.drawing) center=\(brushCanvasCenter) samples=\(path.points.count)")
        endDrawing(reason:"Brush release")
        refreshPreview()
    }

    func recenterBrush() {
        guard tool == .brush else {return}
        cancelDrawing(reason:"Recenter brush")
        brushOffset = .zero
        refreshPreview()
    }

    private func refreshPreview() {
        brushReferenceCursor.isHidden = tool != .brush
        if tool == .brush {
            brushReferenceCursor.center=brushCanvasCenter
        } else {brushEdgeCursor.isHidden=true;brushCenterDot.isHidden=true}
        guard !isTouching else { return }
        if tool == .brush,modelingPreview==nil {
            if let frame=freshBrushFrame(),let input=brushInput(for:frame) {
                showBrushTip(input.point(offset:brushOffset),offset:brushOffset,frame:frame)
            } else {preview.isEnabled=false;screenCursor.isHidden=true;brushEdgeCursor.isHidden=true;brushCenterDot.isHidden=true}
            return
        }
        guard tool != .eraser else {preview.isEnabled=false;screenCursor.isHidden=true;return}
        guard let point = latestTipPoint(showFeedback: false) else { preview.isEnabled = false; screenCursor.isHidden = true; return }
        preview.position = point
        preview.isEnabled = true
    }

    private func captureInterfaceSnapshot() {
        guard let window = arView.window else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        do {
            try FileManager.default.createDirectory(at: drawingCheckDirectory, withIntermediateDirectories: true)
            try image.pngData()?.write(to: drawingCheckDirectory.appendingPathComponent("interaction-controls.png"))
            diagnostic("Interface snapshot captured; safe area=\(window.safeAreaInsets), size=\(window.bounds.size)")
        } catch { diagnostic("Interface snapshot failed: \(error)") }
    }

    private func captureTouchSnapshot(_ name: String) {
        // Wait for a renderer frame; this captures actual button-driven geometry, not synthetic samples.
        Task { await drawingSnapshot(name) }
    }

    private func configureSession() {
        guard ARWorldTrackingConfiguration.isSupported else {
            status = "此设备不支持 AR 绘制"
            return
        }
        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravity
        config.frameSemantics = backgroundMode == .studio ? []:cameraFrameSemantics
        config.planeDetection = [.horizontal,.vertical]
        arView.environment.sceneUnderstanding.options = []
        if supportsOcclusion && occlusionEnabled && backgroundMode == .camera {
            config.sceneReconstruction = .mesh
            arView.environment.sceneUnderstanding.options = [.occlusion]
        } else {
            config.sceneReconstruction = []
            // Remove old reconstruction anchors without resetting world tracking or user artwork.
            for anchor in arView.session.currentFrame?.anchors ?? [] where anchor is ARMeshAnchor {
                arView.session.remove(anchor: anchor)
            }
        }
        if backgroundMode == .camera,let saved=savedStudioOptions {arView.environment.sceneUnderstanding.options=saved}
        arView.debugOptions = []
        arView.session.run(config)
    }

    func undo() {
        cancelAxisControl()
        traceInteraction("HISTORY undo requested; pending=\(transformSteps.count)")
        if transformEnabled,transformOperationStart != nil {
            cancelDrawing(reason:"Undo transform");cancelTransformPreview()
            if let edit=transformSteps.popLast(),case .pen(let before,_,_)=edit {document=before;transformRedoSteps.append(edit)}
            transformPivot=selectionCenter();updateHistoryState();penDirty=true;renderPen(force:true);return
        }
        cancelTransformPreview()
        cancelNativeTouch?()
        cancelDrawing(reason: "Undo")
        guard let edit = history.popLast() else { return }
        switch edit {
        case .pen(let before, _, _): document = before; repairPenCursor()
        case .stroke(let stroke):
            removeStroke(stroke)
        case .eraseStroke(let stroke,let index):
            do {try restoreStroke(stroke,at:index)}
            catch {
                history.append(edit);status="无法恢复笔画，请重试";updateHistoryState();return
            }
        }
        future.append(edit)
        updateHistoryState(); penDirty = true; renderPen(force: true)
    }

    func redo() {
        cancelAxisControl()
        traceInteraction("HISTORY redo requested; pending=\(transformRedoSteps.count)")
        if transformEnabled,transformOperationStart != nil {
            cancelDrawing(reason:"Redo transform");cancelTransformPreview()
            if let edit=transformRedoSteps.popLast(),case .pen(_,let after,_)=edit {document=after;transformSteps.append(edit)}
            transformPivot=selectionCenter();updateHistoryState();penDirty=true;renderPen(force:true);return
        }
        cancelTransformPreview()
        cancelNativeTouch?()
        cancelDrawing(reason: "Redo")
        guard let edit = future.popLast() else { return }
        switch edit {
        case .pen(_, let after, _): document = after; repairPenCursor()
        case .stroke(let stroke):
            do {try restoreStroke(stroke,at:strokes.endIndex)}
            catch {
                future.append(edit);status="无法恢复笔画，请重试";updateHistoryState();return
            }
        case .eraseStroke(let stroke,_):
            removeStroke(stroke)
        }
        history.append(edit)
        updateHistoryState(); penDirty = true; renderPen(force: true)
    }

    func clear() {
        cancelNativeTouch?()
        cancelDrawing(reason: "Clear")
        discardActiveState()
        modelingPreview=nil;faceSession=nil;sweepSession=nil;modelingAtTouch=nil;transformBefore=nil;transformEnabled=false;transformPivot=nil;selectedObjects=[]
        transformOperationStart=nil;transformSteps=[];transformRedoSteps=[]
        strokes.forEach(release)
        strokes.removeAll(keepingCapacity: false)
        discardFuture()
        history.removeAll(); document = BezierDocument(); selection = nil; candidateWorld = nil
        selectedObjectID=nil;selectedNodes=[];pathEditing=false;multiSelect=false;multiModifierActive=false;addingAnchor=false;anchorCandidate=nil;snapState.target=nil;snapReadout=nil
        totalPoints = 0; materials.removeAll()
        updateHistoryState(); penDirty = true; renderPen(force: true)
        status = nil
    }

    private func eraseStroke(at point: CGPoint) {
        guard currentIndex==nil,let frame=arView.session.currentFrame,
              case .normal=frame.camera.trackingState,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.5,
              let (origin,direction)=worldRay(at:point) else {return}
        var nearest:Float = .infinity
        var selectedIndex:Int?
        for index in strokes.indices.reversed() {
            if let depth=StrokePath.hitDistance(strokes[index].retainedPoints,origin:origin,direction:direction,radius:strokes[index].radius),depth<nearest {
                nearest=depth
                selectedIndex=index
            }
        }
        guard let index=selectedIndex else {return}
        let stroke=strokes[index]
        removeStroke(stroke)
        push(.eraseStroke(stroke,index:index))
        status=nil
    }

    private func removeStroke(_ stroke: Stroke) {
        guard let index=strokes.firstIndex(where:{$0.model === stroke.model}) else {return}
        strokes.remove(at:index)
        totalPoints-=stroke.pointCount
        release(stroke)
    }

    private func restoreStroke(_ stroke: Stroke,at index: Int) throws {
        guard let first=stroke.retainedPoints.first else {throw StrokeMesh.GeometryError.invalidPoints}
        let isDot=stroke.retainedPoints.count==1
        let mesh=isDot ? dotMesh:try StrokeMesh.generate(points:stroke.retainedPoints,radius:stroke.radius)
        stroke.model.model=ModelComponent(mesh:mesh,materials:[brushMaterial(stroke.color)])
        stroke.model.position=isDot ? first:.zero
        stroke.model.scale=SIMD3(repeating:isDot ? stroke.radius/StrokePath.radius:1)
        stroke.anchor.addChild(stroke.model)
        arView.scene.addAnchor(stroke.anchor)
        strokes.insert(stroke,at:min(index,strokes.endIndex))
        totalPoints+=stroke.pointCount
    }

    private func release(_ stroke: Stroke) {
        stroke.model.model = nil
        stroke.anchor.removeFromParent()
        stroke.model.removeFromParent()
    }

    private func discardActiveState() {
        currentIndex = nil
        path.clear()
        dirty = false
        blockedUntilRelease = isTouching
    }

    private func finishStroke() {
        if !blockedUntilRelease, let target = finalTarget, let index = currentIndex {
            if totalPoints + penPointCount(document) < Self.maxTotalPoints, path.finish(at: target) {
                totalPoints += 1
                strokes[index].pointCount += 1
            }
            dirty = true
        }
        if let last = path.points.last { diagnostic("INPUT final world=\(last), totalPoints=\(totalPoints)") }
        input = nil
        touchStart = nil
        touchCurrent = nil
        touchStartFixed = nil; cursorStartFixed = nil
        strokeViewport = nil
        strokeOrientation = nil
        lastCameraPosition = nil
        finalTarget = nil

        if let index = currentIndex {
            diagnostic("Finalize stroke \(index), samples=\(path.points.count), anchored=\(strokes[index].anchor.isAnchored)")
        }
        rebuildMesh()
        if let index = currentIndex {
            strokes[index].retainedPoints = path.points
            push(.stroke(strokes[index]))
        }
        currentIndex = nil
        path.clear()
        dirty = false
    }

    private func stopDrawing(_ message: String) {
        finalTarget = nil
        finishStroke()
        blockedUntilRelease = true
        status = message
        diagnostic("Drawing stopped: \(message)")
    }

    private func diagnostic(_ message: String) {
        logger.info("\(message, privacy: .public)")
        if diagnosticsEnabled {
            print("[ARBrush.Drawing] \(message)")
            diagnosticLines.append("\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime)) \(message)")
            if diagnosticLines.count > 200 { diagnosticLines.removeFirst() }
            let directory = drawingCheckDirectory
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? diagnosticLines.joined(separator: "\n").write(to: directory.appendingPathComponent("trace.txt"), atomically: true, encoding: .utf8)
        }
    }

    private func pipelineState(_ message: String, userMessage: String? = nil) {
        guard lastPipelineState != message else { return }
        lastPipelineState = message
        diagnostic(message)
        status = userMessage
    }

    private func update(deltaTime: TimeInterval) {
        if let frame=arView.session.currentFrame {
            if !firstCameraFrame {firstCameraFrame=true;diagnostic("RUN first camera frame after Brush init=\(ProcessInfo.processInfo.systemUptime-startupTime)s, age=\(ProcessInfo.processInfo.systemUptime-frame.timestamp)s")}
            if !firstNormalPose,sessionActive,frame.timestamp>=recoveryEpoch,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25,case .normal=frame.camera.trackingState {firstNormalPose=true;diagnostic("RUN first normal AR pose after Brush init=\(ProcessInfo.processInfo.systemUptime-startupTime)s")}
            if showReferenceGrid,ProcessInfo.processInfo.systemUptime-lastGridWindowCheck>0.5,let referenceGrid {
                lastGridWindowCheck=ProcessInfo.processInfo.systemUptime
                let outside = !latticeDisplay.contains(frame.camera.transform.columns.3.xyz,reference:referenceGrid)
                if outside != gridWindowOutside {gridWindowOutside=outside}
            }
        }
        recoverSessionIfNeeded()
        if axisControlActive,transformKind == .rotate,!virtualViewActive,freshRotationCamera()==nil {
            gizmoDrag=nil
            cancelAxisControl(reason:"Tracking lost")
            cancelNativeTouch?()
        }
        if freeTurn?.phoneStart != nil {samplePhoneRotation()}
        else if let turn=freeTurn,!freeTurnIsValid(turn) {endFreeTurn(commit:false)}
        if virtualViewActive {modelViewport.setCamera(modelCamera)}
        if let frame=arView.session.currentFrame {studioRenderer.update(enabled:backgroundMode == .studio,showGrid:false,reference:referenceGrid ?? studioReference,camera:frame.camera.transform.columns.3.xyz,opacity:Float(gridOpacity),spatialGuideVisible:showReferenceGrid)}
        defer {
            let state="active=\(sessionActive), interrupted=\(sessionInterrupted), recovering=\(recovering), tool=\(tool.rawValue), touch=\(isTouching), dot=\(preview.isEnabled), ringHidden=\(screenCursor.isHidden)"
            if state != cursorStateLog {cursorStateLog=state;diagnostic("CURSOR state: \(state)")}
        }
        if !loggedFirstUpdate {
            loggedFirstUpdate = true
            diagnostic("Scene update subscription is running")
            diagnostic("RUN first scene update after Brush init=\(ProcessInfo.processInfo.systemUptime-startupTime)s")
        }
        if drawingCheckEnabled,
           !drawingCheckStarted, arView.window != nil, let frame = arView.session.currentFrame {
            drawingCheckStarted = true
            Task { await runDrawingCheck(camera: frame.camera.transform) }
        }
        guard !runningDrawingCheck else { return }
        refreshPreview()
        if penContact != nil {_ = updatePenContact()}
        if anchorTouch != nil,let touch=liveTouchLocation?() {updateAnchorCandidate(at:touch)}
        if let camera=arView.session.currentFrame?.camera,case .normal=camera.trackingState {placementHeading.update(camera:camera.transform)}
        updateNewPresetHeading()
        updatePlaneObservations()
        if referenceGrid==nil,!calibrationVisible,let frame=freshBrushFrame() {
            referenceGrid=initialReferenceGrid(frame.camera.transform);penDirty=true
        }
        penElapsed += deltaTime
        renderPen(force: false)
        penRenderer.updateOverlay(document, selection: tool == .pen ? nil : selection, view: arView, show: tool == .select || tool == .pen,
                                  objectID:tool == .pen ? document.draftID:selectedObjectID,editing:tool == .pen || (pathEditing && editPickMode == .points && selectedPath?.construction==nil && selectedPath?.preset==nil),
                                  multiple:tool == .pen ? []:selectedNodes,handles:showHandles,snap:snapState.target,
                                  objects:pathEditing ? []:selectedObjects,pivot:transformEnabled ? transformPivot:nil,axisBasis:transformBasis,activeAxis:transformKind == .scale ? .free:(gizmoDrag?.path.axis ?? transformAxis),curveCandidate:anchorCandidate,extrusionGuide:extrusionGuide,penCandidate:penContact?.candidate,selectedSegment:pathEditing ? selectedSegment:nil,projection:{[weak self] in self?.projectWorld($0)},gizmos:gizmoDisplay)
        if diagnosticsEnabled, !interfaceSnapshotCaptured, arView.window != nil {
            interfaceSnapshotCaptured = true
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                self.captureInterfaceSnapshot()
            }
        }
        guard penContact==nil,isTouching, !blockedUntilRelease else { return }
        advanceMesh(deltaTime: deltaTime)
        guard !blockedUntilRelease else { return }
        if brushContact != nil {sampleBrushContact()}
        else if let point = latestTipPoint(showFeedback: true) { liveSample(point) }
    }

    /// Shared by live AR sampling and the opt-in on-device drawing check.
    private func sample(_ point: SIMD3<Float>) {
        guard !blockedUntilRelease else { return }
        if totalPoints + penPointCount(document) >= Self.maxTotalPoints {
            stopDrawing("Drawing limit reached. Use Undo or Clear to make room.")
            return
        }
        if currentIndex == nil && strokes.count + document.paths.count >= Self.maxStrokes {
            stopDrawing("Stroke limit reached. Use Undo or Clear to make room.")
            return
        }
        // Lightweight 2 mm spatial deadband only; no temporal smoothing or delayed first point.
        switch path.append(point, spacing: 0.002) {
        case .tooClose:
            if brushContact != nil {traceBrushInput("sample","rejected: 2 mm spacing, count=\(path.points.count)")}
            if !loggedFilteredPoint {
                loggedFilteredPoint = true
                diagnostic("Spacing filter skipped stationary/close sample AFTER first dot; retained points=\(path.points.count)")
            }
            return
        case .invalid:
            diagnostic("Rejected nonfinite camera sample")
            return
        case .full:
            stopDrawing("Stroke limit reached. Release, then hold to continue with a new stroke.")
            return
        case .accepted: break
        }
        if currentIndex == nil {
            let strokeColor=color
            let radius=Float(brushWidthMM)*0.0005
            let anchor = AnchorEntity(world: .zero)
            let model = ModelEntity(mesh: dotMesh, materials: [brushMaterial(strokeColor)])
            model.scale=SIMD3(repeating:radius/StrokePath.radius)
            model.position = point // First touch is visible immediately, before there is a tube.
            anchor.addChild(model)
            arView.scene.addAnchor(anchor)
            strokes.append(Stroke(anchor: anchor, model: model, color:strokeColor,radius:radius,pointCount:0))
            currentIndex = strokes.count - 1
            elapsed = 0
            diagnostic("Created stroke \(strokes.count - 1), first world point=\(point)")
        }
        guard let index = currentIndex else { return }
        strokes[index].pointCount += 1
        totalPoints += 1
        if brushContact != nil {traceBrushInput("sample","accepted: count=\(path.points.count)")}
        dirty = true
        if path.points.count >= StrokePath.pointLimit {
            stopDrawing("Stroke limit reached. Release, then hold to continue with a new stroke.")
        } else if elapsed >= 1.0 / 15.0 {
            rebuildMesh()
        }
    }

    private func advanceMesh(deltaTime: TimeInterval) {
        elapsed += deltaTime
        if dirty && elapsed >= 1.0 / 15.0 { rebuildMesh() }
    }

    /// Only enabled by an explicit launch environment; never runs in ordinary app use.
    /// Exercises sampling, throttled updates, finalization and renderer snapshots, not touch delivery.
    private var drawingCheckDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ARBrushDrawingCheck", isDirectory: true)
    }

    private func drawingSnapshot(_ name: String) async {
        try? await Task.sleep(for: .milliseconds(400))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            arView.snapshot(saveToHDR: false) { image in
                let url = self.drawingCheckDirectory.appendingPathComponent("\(name).png")
                if let image, let data = image.pngData() {
                    do {
                        try FileManager.default.createDirectory(at: self.drawingCheckDirectory, withIntermediateDirectories: true)
                        try data.write(to: url)
                        self.diagnostic("Snapshot \(name) saved; size=\(image.size)")
                    } catch {
                        self.diagnostic("Snapshot \(name) could not be saved: \(error)")
                    }
                } else {
                    self.diagnostic("Snapshot \(name) unavailable")
                }
                continuation.resume()
            }
        }
    }

    private func runDrawingCheck(camera: simd_float4x4) async {
        guard strokes.isEmpty, !isTouching else {
            diagnostic("Drawing check skipped: user drawing already exists")
            return
        }
        runningDrawingCheck = true
        let savedColor = color
        let savedOcclusion = occlusionEnabled
        occlusionEnabled = false // Isolate geometry visibility from physical occlusion for this check.
        color = .systemPink
        diagnostic("Synthetic drawing check began; occlusion off")
        await drawingSnapshot("baseline")
        let center = SIMD3(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
            - SIMD3(camera.columns.2.x, camera.columns.2.y, camera.columns.2.z) * Float(tipDistance)
        let right = SIMD3(camera.columns.0.x, camera.columns.0.y, camera.columns.0.z)
        isTouching = true
        sample(center - right * 0.03)
        await drawingSnapshot("first-point")
        for i in 1...6 { sample(center + right * (Float(i) * 0.01 - 0.03)) }
        advanceMesh(deltaTime: 1.0 / 15.0)
        await drawingSnapshot("active-tube")
        // Leave one pending sample to exercise finalization independently of the throttle.
        sample(center + right * 0.04)
        isTouching = false
        diagnostic("After release: retained strokes=\(strokes.count), points=\(totalPoints), active=\(currentIndex != nil)")
        await drawingSnapshot("released-tube")
        undo() // Remove only the synthetic stroke; existing user strokes were prohibited above.
        color = savedColor
        occlusionEnabled = savedOcclusion
        runningDrawingCheck = false
        diagnostic("Synthetic drawing check finished; points=\(totalPoints), strokes=\(strokes.count)")
    }

    private func rebuildMesh() {
        guard dirty, let index = currentIndex else { return }
        dirty = false
        elapsed = 0
        guard path.points.count > 1 else { return }
        do {
            let mesh = try StrokeMesh.generate(points:path.points,radius:strokes[index].radius)
            strokes[index].model.model = ModelComponent(mesh: mesh, materials:[brushMaterial(strokes[index].color)])
            strokes[index].model.scale=SIMD3(repeating:1)
            traceBrushInput("mesh","installed: samples=\(path.points.count), anchored=\(strokes[index].anchor.isAnchored), enabled=\(strokes[index].model.isEnabled)")
            strokes[index].model.position = .zero // Tube vertices already contain world positions.
            if path.points.count <= 3 || !isTouching {
                let bounds = strokes[index].model.visualBounds(relativeTo: nil)
                diagnostic("Tube updated: points=\(path.points.count), anchored=\(strokes[index].anchor.isAnchored), bounds=\(bounds.min)...\(bounds.max)")
            }
        } catch {
            // Keep the last successful mesh and stop further allocation until touch release.
            traceBrushInput("mesh","failed: \(error)")
            diagnostic("Mesh generation failed: \(error)")
            blockedUntilRelease = true
            status = "Could not update this stroke. Release, then try again or use Undo."
        }
    }
}

private extension Brush {
    var draftLastPoint: SIMD3<Float>? {
        guard let i = document.draftIndex else { return nil }
        return document.paths[i].nodes.last?.position
    }
    func projectWorld(_ world: SIMD3<Float>) -> CGPoint? {
        if virtualViewActive {return modelCamera.project(world,size:arView.bounds.size)}
        guard let frame = arView.session.currentFrame, let scene = arView.window?.windowScene,
              simd_dot(world-frame.camera.transform.columns.3.xyz,-frame.camera.transform.columns.2.xyz) > 0 else { return nil }
        let point = frame.camera.projectPoint(world,orientation:scene.effectiveGeometry.interfaceOrientation,viewportSize:arView.bounds.size)
        return arView.bounds.contains(point) ? point : nil
    }
    func cameraDistance(to point: SIMD3<Float>) -> Float? {
        let distance=simd_distance(point,activeCameraTransform.columns.3.xyz)
        return distance.isFinite ? distance:nil
    }
    func penPointCount(_ doc: BezierDocument) -> Int {
        var total = 0
        for p in doc.paths {
            if p.construction != nil {
                guard let mesh=try? ModelingGeometry.generate(p) else {return Self.maxTotalPoints+1}
                total+=mesh.geometry.vertices.count;continue
            }
            guard let points = try? BezierTessellation.points(p) else { return Self.maxTotalPoints + 1 }
            total += points.count
        }
        return total
    }
    func validDocument(_ doc: BezierDocument) -> Bool {
        doc.paths.count <= 64 && doc.nodeCount <= 1024 && doc.paths.allSatisfy { $0.nodes.count <= 64 }
            && strokes.count + doc.paths.count <= Self.maxStrokes
            && totalPoints + penPointCount(doc) <= Self.maxTotalPoints
            && doc.paths.reduce(0, {sum,p in
                if p.construction != nil {return sum+((try? ModelingGeometry.generate(p).geometry.vertices.count) ?? 40_000)*2}
                let samples=(try? BezierTessellation.points(p)) ?? []
                var count=samples.count
                if count>1,simd_distance(samples[0],samples[count-1])<0.0001 {count-=1}
                return sum + (p.fill.enabled && count<=256 ? SmoothSurface.reservedVertices(boundaryCount:count)*2:0)
            }) <= 65_536
    }
    func discardFuture() {
        future.removeAll()
        updateHistoryState()
    }
    private func push(_ edit: Edit) {
        discardFuture(); history.append(edit)
        if case .pen(_, _, let label) = edit { diagnostic("HISTORY commit: \(label); paths=\(document.paths.count), nodes=\(document.nodeCount)") }
        if history.count > 64 { history.removeFirst(history.count - 64) }
        updateHistoryState()
    }
    func updateHistoryState() {
        canUndo=transformEnabled ? !transformSteps.isEmpty:!history.isEmpty
        canRedo=transformEnabled ? !transformRedoSteps.isEmpty:!future.isEmpty
    }
    func repairPenCursor() {
        selectedFaceID=nil;pendingFaceID=nil;selectedSurfaceID=nil;pendingSurfaceID=nil
        addingAnchor=false;anchorCandidate=nil;blankTouch=nil;anchorTouch=nil;selectedSegment=nil;pendingSegment=nil
        // Node indices describe the previous document and may now refer to different nodes.
        selection=nil;selectedNodes=[];selectionRecency=[];lastActiveNode=nil
        multiModifierActive=false
        let selectableIDs=Set(selectableObjects.map(\.id))
        selectedObjects.formIntersection(selectableIDs)
        if let id=selectedObjectID, !selectableIDs.contains(id) {
            selectedObjectID=document.paths.last(where:{selectedObjects.contains($0.id)})?.id
        }
        if selectedObjectID==nil {pathEditing=false}
        if pathEditing,!availablePickModes.contains(editPickMode),let supported=availablePickModes.first {
            editPickMode=supported
        }
        transformEnabled=false;transformBefore=nil;transformPivot=nil;modelingPreview=nil;faceSession=nil;sweepSession=nil
        transformOperationStart=nil;transformSteps=[];transformRedoSteps=[]
        objectPivot=nil
        candidateWorld = draftLastPoint
    }
    func liveSample(_ point: SIMD3<Float>) {
        if modelingInteraction {
            let now=virtualViewActive ? ProcessInfo.processInfo.systemUptime:(arView.session.currentFrame?.timestamp ?? 0)
            guard finishingTouch || now-lastEditTime>=1.0/15 else {return};lastEditTime=now
            moveModelingPreview(point);return
        }
        if activeTool == .select,transformEnabled {
            guard let before=editBefore else {return}
            let now=virtualViewActive ? ProcessInfo.processInfo.systemUptime:(arView.session.currentFrame?.timestamp ?? 0)
            guard finishingTouch || now-lastEditTime>=1.0/15 else {return};lastEditTime=now
            if transformKind == .rotate {return}
            let delta=point-transformGesturePivot
            let x=Float((touchCurrent?.x ?? 0)-(touchStart?.x ?? 0))
            let value=transformKind == .scale ? exp(x*0.005):x
            applyTransform(before:before,value:value,delta:delta)
            return
        }
        switch activeTool {
        case .brush: sample(point)
        case .pen,.eraser: break
        case .select:
            guard let before = editBefore, let id=selectedObjectID, let i = document.paths.firstIndex(where: { $0.id == id }),let baseline=editReference else { return }
            let touchTravel: CGFloat
            if let start = touchStartFixed, let current = touchCurrent, let window = arView.window {
                let fixed = arView.convert(current, to: window.screen.fixedCoordinateSpace)
                touchTravel = hypot(fixed.x-start.x,fixed.y-start.y)
            } else { touchTravel = 0 }
            let forward = input.map { model in arView.session.currentFrame.map { abs(model.displacement($0.camera.transform.columns.3.xyz)) } ?? 0 } ?? 0
            if !editing, touchTravel < 3, forward < 0.005 { return }
            editing = true
            let now = arView.session.currentFrame?.timestamp ?? 0
            guard finishingTouch || now - lastEditTime >= 1.0/15 else { return }
            lastEditTime = now
            var proposed = document
            // Always derive this drag from its starting document, not successive deltas.
            proposed.paths[i] = before.paths.first(where: { $0.id == id }) ?? proposed.paths[i]
            if pathEditing,let selection,selection.part != .anchor {proposed.paths[i].move(selection,to:point)}
            else {
                let indices = pathEditing ? selectedNodes : Set(proposed.paths[i].nodes.indices)
                proposed.paths[i].translate(indices,by:point-baseline)
            }
            guard validDocument(proposed) else { status = "路径精度或资源限额，当前编辑未应用"; return }
            document = proposed
            if !pathEditing {objectPivot=(id,point)}
            penDirty = true
        }
    }
    func candidatePath() -> BezierPath? {
        if let candidate=penContact?.candidate {return candidate.path()}
        guard tool == .pen,let point=candidateWorld,let i=document.draftIndex else {return nil}
        return PenCandidate(baseline:document.paths[i],point:point,closing:snapState.target?.closure==true).path()
    }
    var rgba: SIMD4<Float> {
        var r: CGFloat=0,g: CGFloat=0,b: CGFloat=0,a: CGFloat=0
        color.getRed(&r,green:&g,blue:&b,alpha:&a)
        return SIMD4(Float(r),Float(g),Float(b),Float(a))
    }
    func renderPen(force: Bool) {
        guard force || (penDirty && penElapsed >= 1.0/15) else { return }
        if let id=selectedSurfaceID,(!pathEditing || tool != .select || !document.paths.contains(where:{$0.id==id && $0.fill.enabled})) {selectedSurfaceID=nil;selectedFaceID=nil}
        solidCache=solidCache.filter {entry in document.paths.contains {$0.id==entry.key}}
        if pathEditing,editPickMode == .surface,!canSelectSurface {selectedSurfaceID=nil;selectedFaceID=nil}
        let candidate = modelingPreview ?? candidatePath()
        do {
            // Preview is a single additional bounded mesh; reserve its points in the scene budget.
            let previewCount = try candidate.map {p in p.construction != nil ? try ModelingGeometry.generate(p).geometry.vertices.count : try BezierTessellation.points(p).count} ?? 0
            let allowed = totalPoints + penPointCount(document) + previewCount <= Self.maxTotalPoints
            try penRenderer.synchronize(document,candidate: allowed ? candidate : nil,selectedID:selectedObjectID,topology:showTopology,surfaceCurves:showSurfaceCurves,grid:displayedGrid,gridOpacity:displayedGridOpacity,denseGrid:true,lattice:latticeDisplay,surfaceSelectionID:modelingPreview == nil ? selectedSurfaceID:nil,surfaceFaceID:selectedFaceID,whiteModel:whiteModel)
            if virtualViewActive {
                modelViewport.synchronize(document,preview:candidate,white:whiteModel,topologyID:showTopology ? selectedObjectID:nil,selection:modelingPreview == nil ? selectedSurfaceID:nil,face:selectedFaceID,grid:displayedGrid,display:latticeDisplay,dense:true,opacity:displayedGridOpacity,geometry:{self.penRenderer.geometry(for:$0)},outlines:{self.penRenderer.outlines(for:$0)},strokes:strokes.map {(ObjectIdentifier($0.model),$0.retainedPoints,self.strokeRGBA($0),$0.radius)},strokeDisplay:strokeDisplay)
            }
            let message=penRenderer.messages[selectedObjectID ?? document.draftID ?? UUID()]
            if fillFeedback != message {fillFeedback=message}
            if !allowed { status = "预览达到资源限额；已确认路径保留" }
            if (axisControlActive && ProcessInfo.processInfo.systemUptime-lastAxisRenderTrace>=0.25) || (force && transformEnabled && axisTraceID != "none") {
                lastAxisRenderTrace=ProcessInfo.processInfo.systemUptime
                traceInteraction("RENDER synchronized id=\(axisTraceID), increment=\(axisValue), objects=\(transformTargets.count), selected=\(String(describing:selectedObjectID))")
            }
            penDirty = false; penElapsed = 0
        } catch {
            penRenderer.clearPreview()
            if axisControlActive {traceInteraction("RENDER failed id=\(axisTraceID), error=\(error)")}
            status = "曲线细分达到精度或资源上限，缩小编辑范围后重试"
        }
    }
    func hitControl(at touch:CGPoint)->PathSelection? {
        guard let path=selectedPath,path.preset==nil,path.construction==nil else {return nil}
        return EditControlHit.find(path:path,selected:selection,handles:showHandles,screen:SIMD2(Float(touch.x),Float(touch.y)),project:{self.projectWorld($0).map {SIMD2(Float($0.x),Float($0.y))}},depth:{self.cameraDistance(to:$0) ?? .infinity})
    }

}

extension Brush {
    var hasDraft: Bool { document.draftIndex != nil }
    var selectionHint: String {
        guard let s=selection, let p=document.paths.first(where:{$0.id==s.pathID}) else { return "" }
        if !p.closed && ((s.node == 0 && s.part == .incoming) || (s.node == p.nodes.count-1 && s.part == .outgoing)) {
            return "此为开放端的外侧控制柄；闭合或续接后参与曲线"
        }
        return "绿色为选中部位，青色为控制柄；点击或拖动编辑"
    }
    var selectedNodeSmooth: Bool {
        guard let s=selection,let p=document.paths.first(where:{$0.id==s.pathID}),p.nodes.indices.contains(s.node) else { return false }
        return p.nodes[s.node].smooth
    }
    func selectPart(_ part: ControlPart) {
        cancelDrawing(reason:"Control part changed")
        selection?.part=part
        if let selection {rememberSelection(selection)}
        if let node=selection?.node,part != .anchor {selectedNodes=[node]}
        penDirty=true
    }
    func finishPen(close: Bool = false) {
        cancelDrawing(reason:"Finish path")
        guard let i=document.draftIndex else { return }
        let before=document
        var next=document
        if close {
            guard next.paths[i].close() else { status="闭合至少需要三个锚点"; return }
        } else { next.paths[i].finished=true }
        next.draftID=nil
        guard validDocument(next) else { status="路径资源或细分达到上限"; return }
        document=next; candidateWorld=nil
        push(.pen(before,next,close ? "闭合路径" : "结束路径")); penDirty=true; renderPen(force:true)
    }
    func cancelDraft() {
        cancelDrawing(reason:"Cancel draft")
        guard let i=document.draftIndex else { return }
        let before=document
        document.paths.remove(at:i); document.draftID=nil; candidateWorld=nil; selection=nil;repairPenCursor()
        push(.pen(before,document,"取消草稿")); penDirty=true; renderPen(force:true)
    }
    func toggleSelectedSmooth() {
        cancelDrawing(reason:"Point kind changed")
        guard let s=selection,let i=document.paths.firstIndex(where:{$0.id==s.pathID}) else { return }
        let before=document
        var next=document; next.paths[i].toggleSmooth(at:s.node)
        guard validDocument(next) else { status="细分达到上限"; return }
        document=next; push(.pen(before,next,"角点/平滑点")); penDirty=true; renderPen(force:true)
    }
    func deleteSelectedPoint() {
        cancelDrawing(reason:"Delete selected anchors")
        guard pathEditing,editPickMode == .points,!selectedNodes.isEmpty,let id=selectedObjectID,let i=document.paths.firstIndex(where:{$0.id==id && $0.construction==nil && $0.preset==nil}) else {return}
        let before=document
        var next=document
        for node in selectedNodes.sorted(by:>) {next.paths[i].delete(at:node)}
        if next.paths[i].nodes.isEmpty {
            next.paths.remove(at:i);if next.draftID==id {next.draftID=nil}
        }
        guard validDocument(next) else {status="删除后的连接超出细分限额";return}
        document=next;selection=nil;selectedNodes=[];lastActiveNode=nil;repairPenCursor()
        push(.pen(before,next,"删除选中锚点"));penDirty=true;renderPen(force:true)
    }
}

extension Brush {
    var selectedPath: BezierPath? { document.paths.first {$0.id==selectedObjectID} }
    var selectionLevel: String {
        if pathEditing,let face=selectedFaceID {return L10n.format("%@ 已选",face==0 ? L10n.text("底面"):face==1 ? L10n.text("顶面"):L10n.format("逻辑面 %ld",face))}
        if pathEditing,selectedSurfaceID != nil {return "曲面已选 · 整体 Fill 区域"}
        if pathEditing,let segment=selectedSegment {return L10n.format("曲线段 %ld · 参数 %.2f",segment.segment+1,Double(segment.t))}
        if pathEditing,let point=selection,point.part != .anchor {return L10n.format("锚点 %ld · %@",point.node+1,L10n.text(point.part.rawValue))}
        if modelingPreview != nil {return "建模预览：拖动定位，显式确认或取消"}
        if transformEnabled {return L10n.format("对象变换：%@ · %@",L10n.text(transformKind.rawValue),L10n.text(transformAxis.rawValue))}
        if multiModifierActive {return "按住空白修饰中：另一指点选锚点"}
        if tool == .pen {return hasDraft ? "拖动预览 · 松手确认" : "松手放置首点"}
        if tool == .brush {return "拖动画布开始绘制"}
        if tool == .eraser {return "点按画笔笔画以整笔擦除"}
        if selectedPath == nil {return "点击 Fill 或 Stroke 选择对象"}
        if pathEditing,let reason=pickModeReason(editPickMode) {return reason}
        if pathEditing,editPickMode == .segments {return "点选路径线段"}
        if pathEditing,editPickMode == .surface {return selectedSolid != nil ? "编辑模式：点选实体逻辑面":"编辑模式：点选 Fill 区域"}
        return pathEditing ? L10n.format("路径编辑 · 已选 %ld 点",selectedNodes.count) : "物体模式：选择对象，按需变换"
    }
    var selectedReference: SIMD3<Float>? {
        guard let p=selectedPath,!p.nodes.isEmpty else {return nil}
        if pathEditing,let segment=selectedSegment,p.nodes.indices.contains(segment.segment) {return CurveInteraction.point(p.nodes[segment.segment],p.nodes[(segment.segment+1)%p.nodes.count],t:segment.t)}
        if pathEditing,let selection {return p.point(selection)}
        if let pivot=objectPivot,pivot.0==p.id {return pivot.1}
        return p.nodes.reduce(SIMD3<Float>.zero) {$0+$1.position}/Float(p.nodes.count)
    }
    func beginPathEditing() {
        finishTransformMode()
        cancelDrawing(reason:"Edit path")
        guard let p=selectedPath,!p.nodes.isEmpty else {return}
        if p.preset != nil {status="先转换为自由路径，再编辑锚点";return}
        if case .loft=p.construction {status="放样结果请编辑参数或源轮廓";return}
        transformEnabled=false;selectedSegment=nil
        pathEditing=true;selectedNodes=[0];selection=PathSelection(pathID:p.id,node:0,part:.anchor);if let selection {rememberSelection(selection)}
    }
    func beginMultiModifier() {cancelDrawing(reason:"Multiselect modifier");multiModifierActive=true}
    func endMultiModifier() {multiModifierActive=false}
    func canBeginModifier(at point: CGPoint) -> Bool {
        tool == .select && pathEditing && editPickMode == .points && !addingAnchor && selectedPath?.preset==nil && selectedPath?.construction==nil && selectedPath != nil && hitControl(at:point)==nil
    }
    func toggleAnchor(at point: CGPoint) {
        guard sessionActive,tool == .select,pathEditing,editPickMode == .points,selectedPath?.preset==nil,selectedPath?.construction==nil,let hit=nearestEditableAnchor(at:point),hit.pathID==selectedObjectID else {return}
        selectAnchorIndex(hit.node,additive:true)
    }
    func selectAnchorIndex(_ index:Int,additive:Bool?=nil) {
        guard pathEditing,let p=selectedPath,p.nodes.indices.contains(index) else {return}
        editPickMode = .points
        selectedSegment=nil;selectedSurfaceID=nil;selectedFaceID=nil
        let hit=PathSelection(pathID:p.id,node:index,part:.anchor)
        selectedNodes=SelectionPolicy.click(selectedNodes,index:index,additive:additive ?? (multiSelect || multiModifierActive))
        if selectedNodes.contains(index) {rememberSelection(hit)}
        if selectedNodes.contains(index) {selection=hit}
        else if let last=lastActiveNode,last.pathID==p.id,selectedNodes.contains(last.node) {selection=last}
        else if let first=SelectionPolicy.lastValid(selectedNodes,order:selectionRecency.filter {$0.pathID==p.id}.map(\.node),valid:p.nodes.indices) {
            selection=PathSelection(pathID:p.id,node:first,part:.anchor);lastActiveNode=selection
        }
        else {selection=nil}
        diagnostic("SELECT mode=\(multiSelect), anchors=\(selectedNodes.sorted()); modifier=\(multiModifierActive)")
    }
    private func rememberSelection(_ element:PathSelection) {
        selectionRecency.removeAll {$0.pathID==element.pathID && $0.node==element.node}
        selectionRecency.append(element)
        if selectionRecency.count>64 {selectionRecency.removeFirst()}
        lastActiveNode=element
    }
    private func collapseSelectionToLast() {
        guard let p=selectedPath,
              let index=SelectionPolicy.lastValid(selectedNodes,order:selectionRecency.filter {$0.pathID==p.id}.map(\.node),valid:p.nodes.indices),
              let last=selectionRecency.last(where:{$0.pathID==p.id && $0.node==index}) else {
            selectedNodes=[];selection=nil;lastActiveNode=nil;return
        }
        selectedNodes=SelectionPolicy.collapse(selectedNodes,last:index,valid:p.nodes.indices);selection=last;lastActiveNode=last
        diagnostic("SELECT single mode: retained node \(index)")
    }
    func beginAppearanceEdit() {cancelDrawing(reason:"Appearance editing");if propertyBefore==nil {propertyBefore=document}}
    func endAppearanceEdit() {
        guard let before=propertyBefore else {return}
        if before != document {push(.pen(before,document,"调整外观"))}
        propertyBefore=nil;penDirty=true;renderPen(force:true)
    }
    func useSingleSelection() {
        cancelDrawing(reason:"Explicit single selection")
        multiModifierActive=false;cancelNativeTouch?();multiSelect=false
        collapseSelectionToLast()
    }
    func changeSelected(_ label: String, _ update: (inout BezierPath)->Void) {
        guard let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}) else {return}
        let before=document
        var next=document;update(&next.paths[i])
        guard next.paths[i].fill.enabled || next.paths[i].stroke.enabled else {status="至少保留 Fill 或 Stroke 一种外观";return}
        if !next.paths[i].stroke.enabled,penRenderer.geometry(for:next.paths[i]) == nil {
            status="先形成有效 Fill，再关闭 Stroke";return
        }
        guard validDocument(next) else {status="超过几何资源上限，调整未应用";return}
        document=next
        if propertyBefore == nil,before != next {push(.pen(before,next,label))}
        penDirty=true;renderPen(force:propertyBefore==nil)
    }
    func setSelectedKind(_ kind: NodeKind) {changeSelected("调整锚点类型") {$0.setKind(kind,at:selectedNodes)}}
}

private extension Brush {
    func nearestEditableAnchor(at point: CGPoint) -> PathSelection? {
        guard let path=selectedPath else {return nil}
        var best:CGFloat=18,result:PathSelection?
        for (i,node) in path.nodes.enumerated() {
            guard let p=projectWorld(node.position) else {continue}
            let d=hypot(p.x-point.x,p.y-point.y)
            if d<best {best=d;result=PathSelection(pathID:path.id,node:i,part:.anchor)}
        }
        return result
    }
    func worldRay(at point: CGPoint) -> (SIMD3<Float>,SIMD3<Float>)? {
        if virtualViewActive {return modelCamera.ray(point,size:arView.bounds.size)}
        guard let frame=arView.session.currentFrame,let scene=arView.window?.windowScene else {return nil}
        let size=arView.bounds.size,o=scene.effectiveGeometry.interfaceOrientation
        let p=frame.camera.projectionMatrix(for:o,viewportSize:size,zNear:0.01,zFar:20),v=frame.camera.viewMatrix(for:o)
        guard let r=ScreenProjection.ray(screen:SIMD2(Float(point.x),Float(point.y)),viewport:SIMD2(Float(size.width),Float(size.height)),inverseProjection:simd_inverse(p),inverseView:simd_inverse(v)) else {return nil}
        return (frame.camera.transform.columns.3.xyz,r)
    }
    func hitObject(at point: CGPoint) -> UUID? {
        var nearest: Float = .infinity
        var result: UUID?
        var pivot:SIMD3<Float>?
        let ray=worldRay(at:point)
        func projectForHit(_ world:SIMD3<Float>)->CGPoint? {projectWorld(world)}

        for p in document.paths where !document.hiddenSourceIDs.contains(p.id) {
            let fillMesh=p.fill.enabled ? penRenderer.geometry(for:p):nil
            if p.fill.enabled,let ray,let mesh=fillMesh,let t=FillGeometry.rayHit(mesh,origin:ray.0,direction:ray.1),t<nearest {nearest=t;result=p.id;pivot=ray.0+ray.1*t}
            if p.stroke.enabled || (p.fill.enabled && fillMesh == nil) {
                let outlines=penRenderer.outlines(for:p)
                for samples in outlines {for j in samples.indices {
                    guard let a=projectForHit(samples[j]) else {continue}
                    let b=j>0 ? (projectForHit(samples[j-1]) ?? a) : a
                    let delta=CGPoint(x:a.x-b.x,y:a.y-b.y),len=delta.x*delta.x+delta.y*delta.y
                    let t=len>0 ? min(1,max(0,((point.x-b.x)*delta.x+(point.y-b.y)*delta.y)/len)):0
                    let d=hypot(point.x-b.x-t*delta.x,point.y-b.y-t*delta.y)
                    if d<22 {
                        let start=j>0 ? samples[j-1]:samples[j],delta=samples[j]-start
                        var alpha=Float(t)
                        if let ray {
                            let length=simd_length_squared(delta),dot=simd_dot(delta,ray.1),w=start-ray.0,denominator=length-dot*dot
                            if denominator>1e-10 {alpha=min(1,max(0,(dot*simd_dot(ray.1,w)-simd_dot(delta,w))/denominator))}
                        }
                        let world=start+delta*alpha
                        if let distance=cameraDistance(to:world),distance<nearest {nearest=distance;result=p.id;pivot=world}
                    }
                }}
            }
        }
        if let result,let pivot {objectPivot=(result,pivot)}
        return result
    }
}

private extension Brush {
    func snappedPoint(_ point: SIMD3<Float>) -> SIMD3<Float> {
        if modelingPreview?.construction != nil {snapState.target=nil;snapReadout=nil;return point}
        guard snapEnabled,let screen=projectWorld(point),(virtualViewActive || arView.session.currentFrame != nil) else {
            snapState.target=nil;if snapReadout != nil {snapReadout=nil};return point
        }
        let camera=activeCameraTransform.columns.3.xyz
        let depth=simd_distance(point,camera)
        var candidates:[(SnapTarget,Float,Float)]=[]
        func add(_ target:SnapTarget) {
            guard let p=projectWorld(target.point) else {return}
            candidates.append((target,Float(hypot(p.x-screen.x,p.y-screen.y)),abs(simd_distance(target.point,camera)-depth)))
        }
        for path in document.paths where !document.hiddenSourceIDs.contains(path.id) {
            for (i,node) in path.nodes.enumerated() {
                if tool == .select,path.id==selectedObjectID,(!pathEditing || selectedNodes.contains(i)) {continue}
                let penClosing=tool == .pen && path.id==document.draftID && i==0 && path.nodes.count>=3
                let editingEnd=tool == .select && pathEditing && !path.closed && path.nodes.count>=4 && path.id==selectedObjectID && selectedNodes.count==1 && selection?.part == .anchor
                let editClosing=editingEnd && ((selection?.node==0 && i==path.nodes.count-1) || (selection?.node==path.nodes.count-1 && i==0))
                let closing=penClosing || editClosing
                if tool == .pen,path.id==document.draftID,i==path.nodes.count-1,!closing {continue}
                add(SnapTarget(pathID:path.id,node:i,point:node.position,closure:closing))
            }
        }
        if let grid=referenceGrid {
            if let previous=snapState.target,previous.pathID==nil {add(previous)}
            if let p=grid.nearest(point) {add(SnapTarget(pathID:nil,node:-1,point:p,closure:false))}
        }
        let snapped=snapState.choose(candidates,enabled:true)
        let text=snapped.map {$0.closure ? "松手闭合路径" : ($0.pathID == nil ? "吸附参考格" : "吸附锚点")}
        if snapReadout != text {snapReadout=text}
        return snapped?.point ?? point
    }
}

extension Brush {
    func prepareLanguageChange() {
        cancelAxisControl();finishTransformMode(confirm:true)
        cancelDrawing(reason:"Language changed")
        multiModifierActive=false;cancelNativeTouch?()
        endAppearanceEdit()
    }
    func displayLanguageChanged() {
        depthReadout=L10n.format("起始深度 %.2f m",tipDistance)
        refreshPreview()
    }
    private func initialReferenceGrid(_ camera:simd_float4x4)->ReferenceGrid {
        var grid=ReferenceGrid(camera:camera,distance:Float(tipDistance))
        let position=camera.columns.3.xyz
        grid.origin=SIMD3(position.x,position.y-1.2,position.z)
        return grid
    }

}

extension Brush {
    var effectiveObjectIDs:Set<UUID> {selectedObjects.isEmpty ? Set([selectedObjectID].compactMap {$0}):selectedObjects}
    var objectGroupCount:Int {effectiveObjectIDs.count}
    var selectableObjects:[BezierPath] {document.paths.filter {!document.hiddenSourceIDs.contains($0.id)}}
    func selectObjectFromList(_ id:UUID) {
        if objectMultiSelect {toggleObject(id);return}
        cancelDrawing(reason:"Select object");cancelTransformPreview()
        selectedObjects=[id];selectedObjectID=id
        if transformEnabled {transformPivot=selectionCenter()}
        penDirty=true
    }
    func toggleObject(_ id:UUID) {
        cancelDrawing(reason:"Object group selection");cancelTransformPreview()
        if selectedObjects.contains(id) {selectedObjects.remove(id)} else {selectedObjects.insert(id);selectedObjectID=id}
        if !selectedObjects.contains(selectedObjectID ?? UUID()) {selectedObjectID=document.paths.last(where:{selectedObjects.contains($0.id)})?.id}
        if transformEnabled {transformPivot=selectionCenter()}
        penDirty=true
    }
    private func modelingCenter(_ path:BezierPath)->SIMD3<Float> {
        if let built=try? ModelingGeometry.generate(path) {return boundsCenter(built.geometry.vertices)}
        if let preset=path.preset {return preset.frame.center}
        return boundsCenter(path.nodes.map(\.position))
    }
    private func boundsCenter(_ points:[SIMD3<Float>])->SIMD3<Float> {
        guard !points.isEmpty else {return .zero}
        let lo=points.reduce(SIMD3<Float>(repeating:.infinity)) {simd_min($0,$1)},hi=points.reduce(SIMD3<Float>(repeating:-.infinity)) {simd_max($0,$1)}
        return (lo+hi)/2
    }
    private func selectionCenter()->SIMD3<Float>? {
        var points:[SIMD3<Float>]=[]
        for p in document.paths where effectiveObjectIDs.contains(p.id) {
            if let geometry=penRenderer.geometry(for:p) {points += geometry.vertices}
            else {points += (try? BezierTessellation.points(p)) ?? p.nodes.map(\.position)}
        }
        return points.isEmpty ? nil:boundsCenter(points)
    }
    private var worldRotationBasis: simd_float3x3 {
        guard let axes=referenceGrid?.axes else {return matrix_identity_float3x3}
        return simd_float3x3(axes[0],axes[1],axes[2])
    }
    private var viewRotationBasis: simd_float3x3 {
        var camera=activeCameraTransform
        if !virtualViewActive,let frame=arView.session.currentFrame,
           let orientation=arView.window?.windowScene?.effectiveGeometry.interfaceOrientation {
            camera=simd_inverse(frame.camera.viewMatrix(for:orientation))
        }
        return simd_float3x3(camera.columns.0.xyz,camera.columns.1.xyz,camera.columns.2.xyz)
    }
    private func poseBasis(_ path:BezierPath)->simd_float3x3 {
        path.localBasis ?? path.preset?.frame.basis ?? (try? PlanarContour(path).frame.basis) ?? matrix_identity_float3x3
    }
    private func objectBasis()->simd_float3x3 {
        switch transformSpace {
        case .world: return worldRotationBasis
        case .view: return viewRotationBasis
        case .local: return selectedPath.map {poseBasis($0)} ?? matrix_identity_float3x3
        }
    }
    private func prepareModeling() {
        cancelDrawing(reason:"Modeling operation")
        endAppearanceEdit();cancelAxisControl();finishTransformMode(confirm:true)
        pathEditing=false;transformEnabled=false;addingAnchor=false;anchorCandidate=nil
    }
    func beginPresetPreview(editExisting:Bool=false,kind:PresetKind = .ellipse) {
        if virtualViewActive {status="创建轮廓请返回 AR 视角";return}
        prepareModeling()
        guard let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState else {status="请先扫描环境，再创建轮廓";return}
        tool = .select
        presetFollowsHeading = !editExisting
        if editExisting,let p=selectedPath,p.preset != nil {modelingPreview=p}
        else {
            guard let point=latestTipPoint(showFeedback:true) else {return}
            presetDirection = .horizontal;placementHeading.update(camera:frame.camera.transform)
            var path=BezierPath(color:rgba)
            path.preset=PresetDefinition(kind:kind,frame:placementHeading.frame(center:point))
            path.rebuildPreset();modelingPreview=path
        }
        presetPlaneBasis=modelingPreview?.preset?.frame;presetAngle=0
        penDirty=true;renderPen(force:true)
    }
    func updatePreset(_ update:(inout PresetDefinition)->Void) {
        guard var path=modelingPreview,var preset=path.preset else {return}
        update(&preset)
        if preset.kind == .polygon {preset.height=preset.width}
        guard preset.width.isFinite,preset.height.isFinite,(0.02...4).contains(preset.width),(0.02...4).contains(preset.height),(3...12).contains(preset.sides) else {status="轮廓尺寸需在 0.02–4 m";return}
        path.preset=preset;path.rebuildPreset();modelingPreview=path;penDirty=true
    }
    func updatePresetDirection() {
        guard let camera=arView.session.currentFrame?.camera.transform else {return}
        guard let center=modelingPreview?.preset?.frame.center else {return}
        presetFollowsHeading=presetDirection == .horizontal && !(document.paths.contains {$0.id==modelingPreview?.id})
        if presetDirection == .horizontal {placementHeading.update(camera:camera);presetPlaneBasis=placementHeading.frame(center:center)}
        else {presetPlaneBasis=ObjectFrame(center:center,camera:camera,direction:presetDirection)}
        updatePresetAngle()
    }
    func updatePresetAngle() {
        guard let basis=presetPlaneBasis else {return}
        let angle=Float(presetAngle)*Float.pi/180
        updatePreset {p in p.frame.u=basis.u*cos(angle)+basis.v*sin(angle);p.frame.v = -basis.u*sin(angle)+basis.v*cos(angle)}
    }
    func convertPresetToPath() {
        guard let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}),document.paths[i].preset != nil else {return}
        prepareModeling()
        let before=document
        document.paths[i].preset=nil
        push(.pen(before,document,"转换为自由路径"));penDirty=true;renderPen(force:true)
    }
    func beginExtrusion(direction choice:SweepDirection?=nil) {
        guard canExtrudeSelection,let path=selectedPath else {return}
        if let face=selectedFaceID,let solid=selectedSolid {beginFaceExtrusion(solid,id:face);return}
        if let choice,let mesh=penRenderer.geometry(for:path) {
            beginSurfaceSweep(path,mesh:mesh,direction:sweepAxis(choice,mesh:mesh),directionChoice:choice)
        } else if path.preset != nil,let planar=try? PlanarContour(path) {
            beginSurfaceSweep(path,mesh:planar.cap,direction:planar.frame.normal,directionChoice:nil)
        } else if let mesh=penRenderer.geometry(for:path) {
            beginSurfaceSweep(path,mesh:mesh,direction:sweepAxis(.normal,mesh:mesh),directionChoice:.normal)
        }
    }

    private func fitsExtrusionPreview(_ path:BezierPath,solid:SolidDefinition)throws {
        guard let index=document.paths.firstIndex(where:{$0.id==path.id}) else {throw SolidFailure.topology}
        var next=document
        next.paths[index]=path
        let previewPoints=try SolidTopology.geometry(solid).vertices.count
        guard totalPoints+penPointCount(document)+previewPoints<=Self.maxTotalPoints,validDocument(next)
        else {throw SolidFailure.budget}
    }
    func updateExtrusion(_ value:Float) {
        guard var path=modelingPreview else {return}
        do {
            if var session=faceSession {
                let solid=try SolidTopology.extrudeFace(session.base,id:session.id,distance:value)
                path.construction = .solid(solid)
                try fitsExtrusionPreview(path,solid:solid)
                session.distance=value;faceSession=session
            } else if var session=sweepSession {
                let solid=try SolidTopology.sweep(mesh:session.mesh,direction:session.direction,distance:value,source:session.source)
                path.construction = .solid(solid)
                try fitsExtrusionPreview(path,solid:solid)
                session.distance=value;sweepSession=session
            } else {return}
            modelingPreview=path;penDirty=true;status=nil
        } catch {status=(error as? SolidFailure)?.rawValue ?? (error as? ModelingFailure)?.rawValue ?? ModelingFailure.invalid.rawValue}
    }
    func beginLoft() {
        prepareModeling()
        let sources=document.paths.filter {effectiveObjectIDs.contains($0.id)}
        guard sources.count==2 else {status="请选择两个独立轮廓，再放样";return}
        do {try ModelingGeometry.compatible(sources[0],sources[1])}
        catch {status=(error as? ModelingFailure)?.rawValue ?? ModelingFailure.pair.rawValue;return}
        var path=BezierPath(color:sources[0].color)
        path.fill=sources[0].fill;path.stroke=sources[0].stroke
        path.nodes=sources[0].nodes;path.closed=true;path.finished=true
        path.construction = .loft(LoftDefinition(sources:sources.map(\.id),first:ContourSnapshot(sources[0]),second:ContourSnapshot(sources[1])))
        do {_=try ModelingGeometry.generate(path)} catch {status=(error as? ModelingFailure)?.rawValue ?? ModelingFailure.invalid.rawValue;return}
        modelingPreview=path;penDirty=true;renderPen(force:true)
    }
    func editLoftParameters() {prepareModeling();guard let path=selectedPath,case .loft=path.construction else {return};modelingPreview=path;penDirty=true;renderPen(force:true)}
    func updateLoft(_ update:(inout LoftDefinition)->Void) {
        guard var path=modelingPreview,case .loft(var loft)=path.construction else {return}
        update(&loft);path.construction = .loft(loft)
        do {_=try ModelingGeometry.generate(path);modelingPreview=path;penDirty=true;status=nil}
        catch {status=(error as? ModelingFailure)?.rawValue ?? ModelingFailure.invalid.rawValue}
    }
    func refreshLoftSources() {
        guard case .loft(let current)=modelingPreview?.construction,
              let a=document.paths.first(where:{$0.id==current.sources.first}),let b=document.paths.first(where:{$0.id==current.sources.last}) else {status="源轮廓不可用，保留当前放样快照";return}
        do {try ModelingGeometry.compatible(a,b)} catch {status=(error as? ModelingFailure)?.rawValue ?? ModelingFailure.pair.rawValue;return}
        updateLoft {loft in
            loft.first=ContourSnapshot(a);loft.second=ContourSnapshot(b);loft.transform=matrix_identity_float4x4
        }
    }
    func confirmModeling() {
        cancelDrawing(reason:"Confirm modeling")
        guard let path=modelingPreview else {return}
        let before=document
        var next=document
        if let i=next.paths.firstIndex(where:{$0.id==path.id}) {next.paths[i]=path} else {next.paths.append(path)}
        guard validDocument(next) else {status="生成对象达到资源上限，预览仍保留";return}
        var operation="Contour"
        if case .extrusion(let value)=path.construction {operation="Extrude height=\(value)m"}
        if case .loft=path.construction {operation="Loft"}
        if case .solid(let solid)=path.construction {operation="Canonical solid vertices=\(solid.vertices.count), faces=\(solid.faces.count), sourceSnapshot=\(solid.source != nil)"}
        diagnostic("MODELING confirmed: operation=\(operation), nodes=\(path.nodes.count)")
        let endFace=faceSession?.endID ?? (sweepSession == nil ? nil : 1)
        presetFollowsHeading=false
        document=next;modelingPreview=nil;faceSession=nil;sweepSession=nil;selectedObjectID=path.id;selectedObjects=[path.id];selection=nil;selectedNodes=[];objectMultiSelect=false;status=nil
        if let endFace,pathEditing {selectSurface(path.id,faceID:endFace)}
        push(.pen(before,next,endFace == nil ? "确认建模":"区域挤出"));penDirty=true;renderPen(force:true)
    }
    func cancelModeling() {cancelDrawing(reason:"Cancel modeling");modelingPreview=nil;faceSession=nil;sweepSession=nil;modelingAtTouch=nil;presetFollowsHeading=false;status=nil;penDirty=true;renderPen(force:true)}
    private func moveModelingPreview(_ point:SIMD3<Float>) {
        guard var path=modelingAtTouch,let baseline=editReference else {return}
        if isExtrusionPreview {
            let original=previewDistanceAtTouch
            let dx=(touchCurrent?.x ?? 0)-(touchStart?.x ?? 0),dy=(touchCurrent?.y ?? 0)-(touchStart?.y ?? 0)
            let distance=original+Float(dx*extrusionDragDirection.x+dy*extrusionDragDirection.y)*0.002
            updateExtrusion(distance);return
        } else if var preset=path.preset {
            if presetFollowsHeading,let current=modelingPreview?.preset {preset.frame.u=current.frame.u;preset.frame.v=current.frame.v}
            preset.frame.center+=point-baseline;path.preset=preset;path.rebuildPreset()
        }
        modelingPreview=path;penDirty=true
    }
    func beginTransformSetup() {
        prepareModeling()
        guard selectedPath != nil else {return}
        transformEnabled=true;transformOperationStart=document;transformSteps=[];transformRedoSteps=[]
        transformPivot=selectionCenter();transformBasis=objectBasis();updateHistoryState()
    }
    func beginTransformPreview() {
        guard transformBefore==nil else {return}
        cancelDrawing(reason:"Numeric transform")
        guard transformAllowed,!effectiveObjectIDs.isEmpty,let pivot=selectionCenter() else {
            traceInteraction("AXIS rejected snapshot: allowed=\(transformAllowed), selected=\(effectiveObjectIDs.count)")
            status=transformAllowed ? "请先选择对象":transformRestriction;return
        }
        transformBefore=document;transformTargets=effectiveObjectIDs;transformBasePivot=pivot;transformPivot=pivot;transformBasis=objectBasis()
    }
    func previewNumericTransform() {
        if transformBefore==nil {beginTransformPreview()}
        guard let before=transformBefore else {return}
        applyTransform(before:before,value:Float(transformValue),delta:nil)
    }
    func commitTransformPreview() {
        guard let before=transformBefore else {return}
        if before != document {appendTransformStep(.pen(before,document,"对象变换"))}
        objectPivot=nil;transformBefore=nil;transformValue=transformKind == .scale ? 1:0;transformPivot=selectionCenter();penDirty=true;renderPen(force:true)
    }
    func cancelTransformPreview() {
        if let before=transformBefore {document=before;transformBefore=nil;penDirty=true}
        transformValue=transformKind == .scale ? 1:0
        if transformEnabled {transformPivot=selectionCenter()}
        if penDirty {renderPen(force:true)}
    }
    private func appendTransformStep(_ edit:Edit) {
        transformSteps.append(edit);transformRedoSteps=[]
        if transformSteps.count>64 {transformSteps.removeFirst(transformSteps.count-64)}
        updateHistoryState()
    }
    func finishTransformMode(confirm:Bool=false) {
        let wasTransforming=transformEnabled
        cancelAxisControl()
        cancelDrawing(reason:"Finish transform operation")
        if confirm {commitTransformPreview()} else {cancelTransformPreview()}
        if !confirm,let original=transformOperationStart {document=original}
        let steps=transformSteps
        transformSteps=[];transformRedoSteps=[];transformOperationStart=nil
        transformEnabled=false;transformAxesVisible=false;transformPivot=nil
        if wasTransforming {status=nil}
        if confirm {for edit in steps {push(edit)}}
        updateHistoryState();penDirty=true;renderPen(force:true)
    }
    private func applyTransform(before:BezierDocument,value:Float,delta:SIMD3<Float>?,axisOverride:TransformAxis?=nil) {
        let activeAxis=axisOverride ?? transformAxis
        guard value.isFinite,transformAllowed else {traceInteraction("TRANSFORM rejected finite=\(value.isFinite), allowed=\(transformAllowed), selected=\(effectiveObjectIDs.count)");status=transformRestriction;return}
        if transformKind == .rotate,activeAxis == .free {status="精确旋转请先选择 X、Y 或 Z 轴";return}
        if transformKind == .scale && !ObjectTransforms.validScale(value) {status="缩放仅支持 0.05–20 倍的正值";return}
        if (transformKind == .rotate && value==0) || (transformKind == .move && value==0 && delta==nil) || (transformKind == .scale && value==1) {
            document=before;transformPivot=transformBasePivot;penDirty=true;return
        }
        let axis:SIMD3<Float>
        switch activeAxis {case .x:axis=transformBasis.columns.0;case .y:axis=transformBasis.columns.1;case .z:axis=transformBasis.columns.2;case .free:axis=transformBasis.columns.0}
        var translation=delta
        if let delta,activeAxis != .free {translation=axis*simd_dot(delta,axis)}
        let matrix=ObjectTransforms.matrix(pivot:transformBasePivot,kind:transformKind,axis:axis,value:value,translation:translation)
        var next=before
        for i in next.paths.indices where transformTargets.contains(next.paths[i].id) {
            ObjectTransforms.apply(matrix,to:&next.paths[i],scale:transformKind == .scale ? value:1)
        }
        guard next.paths.allSatisfy({$0.nodes.allSatisfy {$0.position.isFiniteVector && $0.incoming.isFiniteVector && $0.outgoing.isFiniteVector}}),validDocument(next) else {traceInteraction("TRANSFORM rejected geometry/budget value=\(value)");status="变换超出有效几何或资源范围，未应用";return}
        if axisControlActive,ProcessInfo.processInfo.systemUptime-lastAxisTrace>=0.25 {
            lastAxisTrace=ProcessInfo.processInfo.systemUptime
            let p=next.paths.first {transformTargets.contains($0.id)}
            traceInteraction("TRANSFORM applied id=\(axisTraceID), kind=\(transformKind.rawValue), axis=\(activeAxis.rawValue), increment=\(value), targets=\(transformTargets.count), pivot=\(transformBasePivot), matrixX=\(matrix.columns.0), firstWorld=\(String(describing:p?.nodes.first?.position)), changed=\(before != next)")
        }
        document=next;refreshPoseReference();transformPivot=transformKind == .move ? transformBasePivot+(translation ?? axis*value):transformBasePivot
        penDirty=true
        if transformKind == .rotate {status=nil;return}
        let shown=transformKind == .move ? (translation.map {activeAxis == .free ? simd_length($0):simd_dot($0,axis)} ?? value):value
        status=L10n.format(transformKind == .move ? "移动 · %@ · %.3f m":transformKind == .rotate ? "旋转 · %@ · %.1f°":"等比缩放 · %@ · %.3f×",L10n.text(activeAxis.rawValue),Double(shown))
    }
    func insertPathAnchor(segment:Int,t:Float) {
        guard let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}) else {return}
        cancelDrawing(reason:"Insert anchor")
        let before=document
        var next=document
        guard next.paths[i].insertAnchor(segment:segment,t:t),validDocument(next) else {status="此路径不能插点，或已达到资源上限";return}
        editPickMode = .points;selectedSurfaceID=nil;selectedFaceID=nil
        document=next;selectedSegment=nil;addingAnchor=false;anchorCandidate=nil;pathEditing=true;status="已添加锚点，可直接拖动编辑"
        let inserted=PathSelection(pathID:next.paths[i].id,node:segment+1,part:.anchor)
        selection=inserted;selectedNodes=[inserted.node];rememberSelection(inserted)
        diagnostic("ADD_POINT confirmed: segment=\(segment), t=\(t), nodes=\(next.paths[i].nodes.count), selected=\(inserted.node)")
        push(.pen(before,next,"路径插入锚点"));penDirty=true;renderPen(force:true)
    }
}

private extension Brush {
    func changeBackground() {
        cancelAxisControl();finishTransformMode(confirm:true)
        cancelDrawing(reason:"Background changed")
        endAppearanceEdit();cancelNativeTouch?()
        if backgroundMode == .studio {
            savedStudioOptions=arView.environment.sceneUnderstanding.options;savedRenderOptions=arView.renderOptions
            cameraFrameSemantics=(arView.session.configuration as? ARWorldTrackingConfiguration)?.frameSemantics ?? []
            arView.renderOptions.insert(.disablePersonOcclusion)
            arView.environment.background = .color(UIColor(white:0.10,alpha:1))
            if studioReference==nil,let camera=arView.session.currentFrame?.camera.transform {
                var grid=ReferenceGrid(camera:camera,distance:1)
                grid.origin=SIMD3(camera.columns.3.x,camera.columns.3.y-1.4,camera.columns.3.z);studioReference=grid
            }
        } else {
            arView.environment.background = .cameraFeed()
            if let options=savedRenderOptions {arView.renderOptions=options}
        }
        configureSession() // Same AR session/world; no reset, no document changes.
        if backgroundMode == .camera {savedStudioOptions=nil;savedRenderOptions=nil}
    }
}

extension Brush {
    var operationTitle:String {
        if addingAnchor {return "添加点 · 点选曲线位置"}
        if let path=modelingPreview {
            if faceSession != nil {return "面挤出预览"}
            if sweepSession != nil {return isSurfaceSweep ? "定向曲面挤出预览":"挤出预览"}
            if case .extrusion=path.construction {return "挤出预览"}
            if case .loft=path.construction {return "放样预览"}
            return "创建轮廓预览"
        }
        if transformEnabled {return "变换对象"}
        if pathEditing {return "编辑模式"}
        return tool.rawValue
    }
    var canExtrudeSelection:Bool {
        guard pathEditing,editPickMode == .surface,effectiveObjectIDs.count==1,let path=selectedPath,
              selectedSurfaceID==path.id,canSelectSurface else {return false}
        if selectedFaceID != nil {return selectedSolid != nil}
        return path.construction==nil && path.closed
    }
    var needsSweepDirection:Bool {
        guard canExtrudeSelection,selectedFaceID==nil,let path=selectedPath else {return false}
        return path.preset==nil || (try? PlanarContour(path))==nil
    }
    var loftAvailable:Bool {
        let paths=document.paths.filter {effectiveObjectIDs.contains($0.id)}
        return paths.count==2 && (try? ModelingGeometry.compatible(paths[0],paths[1])) != nil
    }
    var loftSelectionReason:String? {
        let paths=document.paths.filter {effectiveObjectIDs.contains($0.id)}
        guard paths.count==2 else {return nil}
        do {try ModelingGeometry.compatible(paths[0],paths[1]);return nil}
        catch {return (error as? ModelingFailure)?.rawValue ?? ModelingFailure.pair.rawValue}
    }
    var isExtrusionPreview:Bool {faceSession != nil || sweepSession != nil || {if case .extrusion=modelingPreview?.construction {return true};return false}()}
    var isSurfaceSweep:Bool {sweepSession?.allowsDirectionChange == true}
    var isRegionFacePreview:Bool {faceSession != nil}
    var extrusionValue:Double {
        if let session=faceSession {return Double(session.distance)}
        if let session=sweepSession {return Double(session.distance)}
        if case .extrusion(let value)=modelingPreview?.construction {return Double(value)}
        return 0
    }
    var extrusionGuide:(CGPoint,CGPoint)? {
        if let session=faceSession,let face=session.base.faces.first(where:{$0.id==session.id}),
           let normal=SolidTopology.normal(face,session.base) {
            let center=face.boundary.reduce(SIMD3<Float>.zero) {$0+session.base.vertices[Int($1)]}/Float(face.boundary.count)
            return extrusionHandle(center:center,offset:normal*session.distance)
        }
        if let session=sweepSession {
            let center=session.mesh.vertices.reduce(SIMD3<Float>.zero,+)/Float(session.mesh.vertices.count)
            return extrusionHandle(center:center,offset:session.direction*session.distance)
        }
        return nil
    }

    private func extrusionHandle(center:SIMD3<Float>,offset:SIMD3<Float>)->(CGPoint,CGPoint)? {
        guard let start=projectWorld(center) else {return nil}
        let end=projectWorld(center+offset)
        if let end,hypot(end.x-start.x,end.y-start.y)>=24 {return (start,end)}
        let top=arView.safeAreaInsets.top+hudTop+24
        let bottom=arView.bounds.height-arView.safeAreaInsets.bottom-hudBottom-24
        guard bottom-top>=56 else {return nil}
        let y=start.y-top>=56 ? start.y-56 : min(bottom,start.y+56)
        return (start,CGPoint(x:start.x,y:y))
    }
    func dismissExtrudeHelp() {showExtrudeHelp=false;UserDefaults.standard.set(true,forKey:"ARBrush.extrudeHelpDismissed")}
    func startAddingAnchor() {
        editPickMode = .points;selectedSurfaceID=nil
        cancelDrawing(reason:"Add anchor mode")
        guard let path=selectedPath else {return}
        guard path.preset==nil else {status="预设需先转换为自由路径，取消不会修改对象";return}
        if case .loft=path.construction {status="放样结果请编辑参数或源轮廓";return}
        if !pathEditing {beginPathEditing()}
        addingAnchor=true;anchorCandidate=nil;status=nil;multiSelect=false
    }
    func stopAddingAnchor() {cancelDrawing(reason:"Exit add anchor");addingAnchor=false;anchorCandidate=nil;status=nil}
    private func updateAnchorCandidate(at point:CGPoint,force:Bool=false) {
        let now=ProcessInfo.processInfo.systemUptime
        guard force || now-lastAnchorHitTime>=1.0/15 else {return};lastAnchorHitTime=now
        guard let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState,
              sessionActive,!sessionInterrupted,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.5 else {
            anchorCandidate=nil;status="正在恢复空间追踪，请缓慢扫描周围";return
        }
        guard let path=selectedPath else {return}
        anchorCandidate=CurveInteraction.hit(path,screen:SIMD2(Float(point.x),Float(point.y)),project:{world in
            self.projectWorld(world).map {SIMD2(Float($0.x),Float($0.y))}
        },depth:{self.cameraDistance(to:$0) ?? .infinity})
        status=anchorCandidate==nil ? "请点选高亮路径上的位置":"松手在候选位置添加锚点"
    }
    func clearCanvasSelection() {
        guard tool == .select,!addingAnchor,!multiModifierActive else {return}
        cancelDrawing(reason:"Blank canvas tap")
        selectedFaceID=nil;pendingFaceID=nil;selectedSurfaceID=nil;pendingSurfaceID=nil;pendingFaceID=nil
        selection=nil;selectedNodes=[];selectionRecency=[];lastActiveNode=nil;selectedSegment=nil;status=nil
        if !pathEditing {selectedObjectID=nil;selectedObjects=[];objectPivot=nil}
        diagnostic("SELECT blank tap: objectRetained=\(pathEditing)")
        penDirty=true;renderPen(force:true)
    }
    func smoothClosedSeam() {
        guard let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}),document.paths[i].closed else {return}
        cancelDrawing(reason:"Smooth seam")
        let before=document
        var next=document;next.paths[i].setKind(.automatic,at:[0])
        guard validDocument(next) else {status="路径精度或资源限额，当前编辑未应用";return}
        document=next
        push(.pen(before,document,"平滑闭合接缝"));penDirty=true;renderPen(force:true)
    }
}

extension Brush {
    var gridSnapStatus:String {
        if !snapEnabled {return "Snap 已关闭，参考格仅供观察"}
        if referenceGrid==nil {return "Snap 吸附锚点；校准参考格后可吸附 10 cm 格点"}
        return "Snap 开启：即使参考格隐藏或透明，仍可吸附；格点间距 10 cm"
    }
    var gridSpacingReadout:String {
        L10n.format("立体格距 %.2f m · Snap 10 cm，吸附范围沿用校准参考",Double(latticeDisplay.spacing))
    }
}

extension Brush {
    var axisFeedback:String {
        if transformKind == .rotate {
            if effectiveObjectIDs.count != 1 {return L10n.text("混合姿态")}
            let pivotAxis=transformAxis
            if let degrees=absoluteDegrees(pivotAxis) {return L10n.format("%@ %.1f°",pivotAxis.rawValue,degrees)}
            return L10n.text("世界姿态")
        }
        return L10n.format(transformKind == .move ? "Δ %+.3f m":"%.3f×",axisValue)
    }
    func beginAxisControl(_ axis:TransformAxis,selectButton:Bool=true) {
        guard transformKind != .rotate || virtualViewActive || freshRotationCamera() != nil else {status="追踪恢复后再开始旋转";return}
        guard transformEnabled else {traceInteraction("AXIS rejected down: transform mode inactive");return}
        cancelAxisControl();cancelDrawing(reason:"Axis control began");cancelTransformPreview()
        axisTraceID=String(UUID().uuidString.prefix(8));lastAxisTrace=0;lastAxisRenderTrace=0
        if selectButton {transformAxis=axis}
        beginTransformPreview();axisControlActive=transformBefore != nil
        axisValue=transformKind == .scale ? 1:0;lastAxisUpdate=0
        traceInteraction("AXIS began id=\(axisTraceID), kind=\(transformKind.rawValue), axis=\(axis.rawValue), space=\(transformSpace.rawValue), active=\(axisControlActive), snapshot=\(transformBefore != nil), targets=\(transformTargets.count), pivot=\(transformBasePivot)")
    }
    func previewAxisControl(_ value:Double,force:Bool=false,axisOverride:TransformAxis?=nil) {
        guard axisControlActive,let before=transformBefore,value.isFinite else {
            if ProcessInfo.processInfo.systemUptime-lastAxisTrace>=0.25 {lastAxisTrace=ProcessInfo.processInfo.systemUptime;traceInteraction("AXIS sample rejected active=\(axisControlActive), snapshot=\(transformBefore != nil), finite=\(value.isFinite), value=\(value)")};return
        }
        let now=ProcessInfo.processInfo.systemUptime
        guard force || now-lastAxisUpdate>=1.0/15 else {return};lastAxisUpdate=now
        axisValue=value;applyTransform(before:before,value:Float(value),delta:nil,axisOverride:axisOverride)
        if virtualViewActive {renderPen(force:true)}
    }
    func resetAxisControl() {
        guard axisControlActive,let before=transformBefore else {return}
        if document != before {document=before;penDirty=true}
        let value:Double=transformKind == .scale ? 1:0
        if axisValue != value {axisValue=value}
    }
    func endAxisControl(commit:Bool) {
        guard axisControlActive else {return}
        let value=axisValue,changed=transformBefore.map {$0 != document} ?? false
        axisControlActive=false
        if commit {commitTransformPreview()}else {cancelTransformPreview();axisValue=transformKind == .scale ? 1:0}
        traceInteraction("AXIS ended id=\(axisTraceID), commit=\(commit), value=\(value), changed=\(changed), retained=\(commit && changed), historySteps=\(transformSteps.count), snapshotCleared=\(transformBefore==nil)")
    }
    func cancelAxisControl(reason:String="Controller cancellation") {
        if axisControlActive {traceInteraction("AXIS cancel id=\(axisTraceID), reason=\(reason)")}
        endAxisControl(commit:false)
    }
}

private extension Brush {
    func updateNewPresetHeading() {
        let now=ProcessInfo.processInfo.systemUptime
        guard presetFollowsHeading,sessionActive,now-lastHeadingUpdate>=1.0/15,
              let camera=arView.session.currentFrame?.camera,case .normal=camera.trackingState,
              var path=modelingPreview,var preset=path.preset else {return}
        lastHeadingUpdate=now;placementHeading.update(camera:camera.transform)
        let basis=placementHeading.frame(center:preset.frame.center),next=placementHeading.frame(center:preset.frame.center,offset:Float(presetAngle)*Float.pi/180)
        presetPlaneBasis=basis
        if simd_distance(preset.frame.u,next.u)>0.0001 || simd_distance(preset.frame.v,next.v)>0.0001 {
            preset.frame=next;path.preset=preset;path.rebuildPreset();modelingPreview=path;penDirty=true
        }
    }
}

extension Brush {
    func beginRoomCalibration() {
        guard !calibrationVisible else {return}
        guard let grid=referenceGrid ?? freshBrushFrame().map({initialReferenceGrid($0.camera.transform)}) else {
            status="请先等待空间追踪恢复，再校准";return
        }
        cancelDrawing(reason:"Reference calibration");cancelAxisControl();finishTransformMode(confirm:true)
        gridHeight=Double(grid.origin.y);gridYaw=Double(grid.yaw)*180/Double.pi
        floorObservationLabel="手动地面高度，相对 AR 会话原点；不是扫描结果"
        calibrationBase=grid;calibrationStep = .floor;calibrationVisible=true;status=nil;penDirty=true
    }
    func useDetectedCalibrationHeight() {
        guard calibrationVisible,let frame=freshBrushFrame(),
              let ground=planeStability.ground(below:frame.camera.transform.columns.3.y) else {return}
        gridHeight=Double(ground.center.y)
        floorObservationLabel=ground.kind == .floor ? "已检测地面，请确认高度与竖直":"已检测水平面，请确认它是地面"
    }
    func confirmCalibrationFloor() {
        guard calibrationPreview != nil else {return}
        calibrationStep = .heading
    }
    func applyStableWallHeading() {
        guard calibrationVisible,let yaw=planeStability.wallYaw(near:Float(gridYaw)*Float.pi/180) else {return}
        gridYaw=Double(yaw)*180/Double.pi
    }
    func aimCalibrationHeading() {
        guard calibrationVisible,let frame=freshBrushFrame() else {return}
        let forward = -frame.camera.transform.columns.2.xyz
        if hypot(forward.x,forward.z)>0.01 {gridYaw=Double(atan2(-forward.x,-forward.z))*180/Double.pi}
    }
    func returnToCalibrationFloor() {calibrationStep = .floor}
    func finishCalibration() {
        guard calibrationStep == .heading,let draft=calibrationPreview else {return}
        referenceGrid=draft;gridPinned=true;referenceCalibrated=true
        calibrationBase=nil;calibrationVisible=false;status=nil;penDirty=true
        snapState.target=nil;snapReadout=nil
        diagnostic("CALIBRATION confirmed reference only: height=\(gridHeight) yaw=\(gridYaw)")
        renderPen(force:true)
    }
    func cancelCalibration() {
        calibrationBase=nil;calibrationVisible=false;status=nil;penDirty=true
        renderPen(force:true)
    }
    private func updatePlaneObservations() {
        let now=ProcessInfo.processInfo.systemUptime
        guard sessionActive,now-lastPlaneObservation>=0.25,
              let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState else {return}
        lastPlaneObservation=now
        let samples=frame.anchors.compactMap {anchor -> PlaneSample? in
            guard let a=anchor as? ARPlaneAnchor else {return nil}
            let center=(a.transform*SIMD4(a.center,1)).xyz,n=a.transform.columns.1.xyz
            let kind:PlaneKind
            switch a.classification {case .floor:kind = .floor;case .wall:kind = .wall;case .none:kind = .unknown;default:kind = .other}
            return PlaneSample(id:a.identifier,center:center,normal:simd_normalize(n),area:a.planeExtent.width*a.planeExtent.height,kind:kind,horizontal:a.alignment == .horizontal)
        }
        planeStability.observe(samples,time:now)
        let ground=planeStability.ground(below:frame.camera.transform.columns.3.y) != nil,wall=planeStability.wallYaw(near:Float(gridYaw)*Float.pi/180) != nil
        if stableGroundAvailable != ground {stableGroundAvailable=ground;diagnostic("CALIBRATION stable ground available=\(ground)")}
        if stableWallAvailable != wall {stableWallAvailable=wall;diagnostic("CALIBRATION stable wall heading available=\(wall)")}
    }
}

extension Brush {
    var axisMenuSafeRect:CGRect {
        guard let window=arView.window else {return arView.bounds}
        return window.bounds.inset(by:UIEdgeInsets(top:window.safeAreaInsets.top+4,left:window.safeAreaInsets.left+8,bottom:window.safeAreaInsets.bottom+4,right:window.safeAreaInsets.right+8))
    }
}

extension Brush {
    func setLatticeDisplay(extent:Float?=nil,spacing:Float?=nil) {
        var next=latticeDisplay
        if let extent {next.extent=extent};if let spacing {next.spacing=spacing}
        guard next.parametersValid else {latticeNote="请选择有效的格架范围与格距";return}
        guard next.valid else {
            latticeNote=L10n.format("此组合需 %ld 条格线，上限 %ld；请缩小范围或加大格距",next.logicalLineCount,LatticeDisplay.lineLimit);return
        }
        latticeDisplay=next;latticeNote=nil;penDirty=true
    }
}

private extension Brush {
    func penCenterPoint()->SIMD3<Float>? {
        guard sessionActive,!sessionInterrupted,!recovering,let frame=arView.session.currentFrame,
              ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25,case .normal=frame.camera.trackingState,
              let ray=worldRay(at:usableCanvasCenter),ray.0.isFiniteVector,ray.1.isFiniteVector else {
            penGesture.cancel();waitingForPose=true;preview.isEnabled=false;screenCursor.isHidden=true
            if status != "正在恢复空间追踪，请缓慢扫描周围" {status="正在恢复空间追踪，请缓慢扫描周围"}
            return nil
        }
        if waitingForPose {waitingForPose=false;if status == "正在恢复空间追踪，请缓慢扫描周围" {status=nil};diagnostic("PEN center cursor recovered")}
        guard let raw=CenterPenProjection.point(origin:ray.0,ray:ray.1,distance:Float(penDistance)) else {penGesture.cancel();preview.isEnabled=false;screenCursor.isHidden=true;return nil}
        let point=snappedPoint(raw)
        if candidateWorld != point {candidateWorld=point;penDirty=true};preview.position=point;preview.isEnabled=true
        screenCursor.center=projectWorld(point) ?? usableCanvasCenter;screenCursor.isHidden=false
        screenCursor.layer.borderColor=UIColor.systemYellow.cgColor
        let text=L10n.format("钢笔距相机 %.2f m",Double(simd_distance(point,ray.0)))
        if depthReadout != text {depthReadout=text}
        return point
    }
    func beginPenContact(at touch:CGPoint) {
        guard let point=penCenterPoint(),let frame=arView.session.currentFrame,let scene=arView.window?.windowScene else {penGesture.cancel();return}
        let captured=penGesture.down(time:ProcessInfo.processInfo.systemUptime,point:SIMD2(Float(touch.x),Float(touch.y)),depth:Float(penDistance))
        let baseline=document.draftIndex.map {document.paths[$0]} ?? BezierPath(color:rgba)
        let value=captured ? PenCandidate(baseline:baseline,point:point,closing:snapState.target?.closure==true && baseline.nodes.count>=3):nil
        penContact=PenContact(candidate:value,viewport:arView.bounds.size,orientation:scene.effectiveGeometry.interfaceOrientation,planeNormal:captured ? -frame.camera.transform.columns.2.xyz:nil)
        activeTool = .pen;touchStart=touch;touchCurrent=touch;isTouching=true
        diagnostic("PEN down phase=\(penGesture.phase), center=\(usableCanvasCenter), distance=\(penDistance), captured=\(String(describing:value?.point))")
        penDirty=true;renderPen(force:true)
    }
    @discardableResult func updatePenContact()->SIMD3<Float>? {
        guard var contact=penContact,let touch=touchCurrent else {return nil}
        guard sessionActive,!sessionInterrupted,!recovering,let frame=arView.session.currentFrame,
              ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25,case .normal=frame.camera.trackingState,
              contact.viewport==arView.bounds.size,contact.orientation==arView.window?.windowScene?.effectiveGeometry.interfaceOrientation,
              RawTracking.usable(frame.camera.transform.columns.3.xyz,after:contact.lastCamera) else {
            penGesture.cancel();cancelPenContact();status="追踪不稳定，请扫描环境后重新落笔";return nil
        }
        contact.lastCamera=frame.camera.transform.columns.3.xyz
        let old=penGesture.phase
        if let distance=penGesture.move(time:ProcessInfo.processInfo.systemUptime,point:SIMD2(Float(touch.x),Float(touch.y))) {
            if penDistance != Double(distance) {penDistance=Double(distance)}
            let boundary=distance<=0.10 || distance>=8
            if boundary {status=distance<=0.10 ? "已到最近绘制距离，向上拖动增加距离":"已到最远绘制距离，向下拖动减小距离"}
            else if depthBoundaryActive {status=nil}
            depthBoundaryActive=boundary
        }
        if penGesture.phase == .cancelled {penGesture.cancel();cancelPenContact();status="双击落点；第二下按住后拖动调柄";return nil}
        if old != .handles,penGesture.phase == .handles {contact.handleOrigin=touch;diagnostic("PEN captured anchor locked; handle editing began");status="锚点已固定，拖动调整成对控制柄"}
        if var value=contact.candidate,let normal=contact.planeNormal,let origin=contact.handleOrigin,
           let aRay=worldRay(at:origin),let bRay=worldRay(at:touch),
           let a=PenPlaneProjection.intersection(origin:aRay.0,ray:aRay.1,point:value.point,normal:normal),
           let b=PenPlaneProjection.intersection(origin:bRay.0,ray:bRay.1,point:value.point,normal:normal),simd_length(b-a)<=4 {
            if hypot(touch.x-origin.x,touch.y-origin.y)>=3,simd_length(b-a)>=0.001 {contact.draggedHandle=true}
            if contact.draggedHandle {value.tangent=b-a;contact.candidate=value}
        }
        penContact=contact;penDirty=true
        guard let value=contact.candidate else {return penCenterPoint()}
        let text=L10n.format("固定锚点 · 距相机 %.2f m",Double(simd_distance(value.point,frame.camera.transform.columns.3.xyz)))
        if depthReadout != text {depthReadout=text}
        candidateWorld=value.point;preview.position=value.point;preview.isEnabled=true
        if let screen=projectWorld(value.point) {screenCursor.center=screen;screenCursor.isHidden=false}else {screenCursor.isHidden=true}
        return value.point
    }
    func releasePenContact() {
        _ = updatePenContact()
        guard penContact != nil,let touch=touchCurrent else {return}
        let commit=penGesture.up(time:ProcessInfo.processInfo.systemUptime,point:SIMD2(Float(touch.x),Float(touch.y)))
        if commit {confirmPenContact()}else {cancelPenContact()}
    }
    func confirmPenContact() {
        guard let contact=penContact,let candidate=contact.candidate,let path=candidate.path() else {cancelPenContact();return}
        let before=document
        var next=document
        if let i=next.draftIndex {next.paths[i]=path}else {next.paths.append(path)}
        next.draftID=path.closed ? nil:path.id
        guard validDocument(next) else {cancelPenContact();status="点过近或已达到路径限额，草稿已保留";return}
        document=next;selectedObjectID=path.id
        let index=candidate.closing ? 0:path.nodes.count-1
        selection=PathSelection(pathID:path.id,node:index,part:.anchor);selectedNodes=[index]
        push(.pen(before,next,candidate.closing ? "靠近起点闭合":contact.draggedHandle ? "新增锚点并调整控制柄":"新增锚点"))
        diagnostic("PEN commit nodes=\(path.nodes.count), manual=\(contact.draggedHandle), closed=\(path.closed), world=\(candidate.point)")
        penGesture.cancel();cancelPenContact()
        status=contact.draggedHandle ? "已添加手动平滑点，自动切线不会覆盖控制柄":"已添加自动平滑点"
    }
    func cancelPenContact() {
        guard penContact != nil else {return}
        penContact=nil;candidateWorld=nil;isTouching=false
        snapState.target=nil;snapReadout=nil;touchStart=nil;touchCurrent=nil
        penDirty=true;penRenderer.clearPreview();renderPen(force:true)
    }
}

extension Brush {
    func setPenDistance(_ value:Double) {
        guard value.isFinite else {return}
        cancelDrawing(reason:"Pen distance settings")
        penDistance=min(8,max(0.10,value));refreshPreview()
    }
    func addCenterPenPoint() {
        cancelDrawing(reason:"Accessible add point")
        guard tool == .pen,!calibrationVisible,let point=penCenterPoint(),let scene=arView.window?.windowScene else {return}
        let baseline=document.draftIndex.map {document.paths[$0]} ?? BezierPath(color:rgba)
        penContact=PenContact(candidate:PenCandidate(baseline:baseline,point:point,closing:snapState.target?.closure==true && baseline.nodes.count>=3),viewport:arView.bounds.size,orientation:scene.effectiveGeometry.interfaceOrientation)
        confirmPenContact()
    }
    var transformAllowed:Bool {!effectiveObjectIDs.isEmpty}
    var transformRestriction:String {"请先选择对象"}
    func enterTransform(_ kind:TransformKind) {
        if !transformEnabled {beginTransformSetup()}
        cancelAxisControl();cancelDrawing(reason:"New transform operation");cancelTransformPreview()
        transformKind=kind;transformAxis = .free;transformAxesVisible=true
        if !transformAllowed {status=transformRestriction}
    }
    func deleteSelectedObjects() {
        guard tool == .select,!pathEditing,!transformEnabled,modelingPreview==nil else {return}
        cancelDrawing(reason:"Delete objects")
        let before=document,ids=effectiveObjectIDs
        document.paths.removeAll {ids.contains($0.id)}
        if let id=document.draftID,ids.contains(id) {document.draftID=nil}
        selectedObjectID=nil;selection=nil;selectedNodes=[];selectedObjects=[]
        if before != document {push(.pen(before,document,"删除对象"))}
        penDirty=true;renderPen(force:true)
    }
    var canStartFingerPair: Bool {
        tool == .select && transformEnabled && transformKind == .rotate && freeRotationInput == .finger &&
        !pathEditing && !controlMenuPresented && !calibrationVisible && sessionActive && !axisControlActive
    }
    var acceptsRotationPair: Bool {freeTurn != nil && freeRotationInput == .finger}

    func beginFingerPair(at point:CGPoint,second:CGPoint) {
        guard canStartFingerPair else {return}
        beginFreeTurn(at:point)
        sampleFreeFingers(point,second:second)
    }
    var phoneRotationRestriction: String? {
        if virtualViewActive {return "手机旋转仅在 AR 视角可用"}
        if pathEditing || effectiveObjectIDs.count != 1 {return "手机旋转需要在物体模式选择单个物体"}
        return nil
    }

    func toggleFreeRotationInput() {
        if freeRotationInput == .finger,let reason=phoneRotationRestriction {status=reason;return}
        cancelDrawing(reason:"Free rotation input changed")
        cancelAxisControl();cancelTransformPreview()
        freeRotationInput = freeRotationInput == .finger ? .phone:.finger
        transformAxis = .free
        status=nil
    }

    private func freshRotationCamera() -> simd_float4x4? {
        guard let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState,
              !sessionInterrupted,!recovering,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25 else {return nil}
        return frame.camera.transform
    }

    private func beginFreeTurn(at point:CGPoint) {
        guard !pathEditing,transformAllowed,let pivot=selectionCenter() else {return}
        var phoneStart:PhoneTranslationRotation?
        if freeRotationInput == .phone {
            if let reason=phoneRotationRestriction {status=reason;return}
            guard let camera=freshRotationCamera() else {status="追踪恢复后再开始旋转";return}
            phoneStart=PhoneTranslationRotation(origin:camera.columns.3.xyz,basis:viewRotationBasis)
        } else if !virtualViewActive,freshRotationCamera()==nil {status="追踪恢复后再开始旋转";return}
        cancelTransformPreview()
        var finger=FingerRotation(basis:viewRotationBasis)
        finger.sample(point,second:nil)
        freeTurn=FreeTurn(before:document,pivot:pivot,ids:effectiveObjectIDs,viewport:arView.bounds.size,
                          orientation:arView.window?.windowScene?.effectiveGeometry.interfaceOrientation,
                          phoneStart:phoneStart,finger:finger)
        phoneRotationActive=phoneStart != nil
        if phoneRotationActive {status="手机旋转已激活，松手固定"}
    }

    private func freeTurnIsValid(_ turn:FreeTurn)->Bool {
        sessionActive && turn.viewport==arView.bounds.size &&
        turn.orientation==arView.window?.windowScene?.effectiveGeometry.interfaceOrientation &&
        (virtualViewActive ? turn.phoneStart==nil : freshRotationCamera() != nil)
    }

    func sampleFreeFingers(_ point:CGPoint,second:CGPoint?) {
        guard var turn=freeTurn,turn.phoneStart==nil else {return}
        guard freeTurnIsValid(turn) else {endFreeTurn(commit:false);return}
        turn.finger.sample(point,second:second)
        previewFreeTurn(turn.finger.rotation,turn:&turn)
    }

    private func samplePhoneRotation() {
        guard var turn=freeTurn,let start=turn.phoneStart else {return}
        guard freeTurnIsValid(turn),let current=freshRotationCamera() else {endFreeTurn(commit:false);return}
        previewFreeTurn(start.rotation(at:current.columns.3.xyz),turn:&turn)
    }

    private func previewFreeTurn(_ q:simd_quatf,turn:inout FreeTurn) {
        let changed = !RotationPose.isIdentity(q * turn.appliedRotation.inverse)
        if changed {turn.appliedRotation=q}
        freeTurn=turn
        if changed {previewRotation(q,before:turn.before,pivot:turn.pivot,ids:turn.ids)}
    }

    private func endFreeTurn(commit:Bool) {
        guard let turn=freeTurn else {return}
        freeTurn=nil
        phoneRotationActive=false
        if !commit {document=turn.before}
        else if document != turn.before {appendTransformStep(.pen(turn.before,document,"对象变换"))}
        refreshPoseReference()
        status=nil;penDirty=true;renderPen(force:true)
    }

    private func previewRotation(_ q:simd_quatf,before:BezierDocument,pivot:SIMD3<Float>,ids:Set<UUID>) {
        var next=before
        if !RotationPose.isIdentity(q) {
            var matrix=simd_float4x4(q)
            matrix.columns.3=SIMD4(pivot-(matrix*SIMD4(pivot,0)).xyz,1)
            for i in next.paths.indices where ids.contains(next.paths[i].id) {
                ObjectTransforms.apply(matrix,to:&next.paths[i])
            }
            guard validDocument(next) else {return}
        }
        guard next != document else {return}
        document=next;transformPivot=pivot;refreshPoseReference();penDirty=true
        if virtualViewActive {renderPen(force:true)}
    }

    private var worldPoseAngles:SIMD3<Float>? {
        guard effectiveObjectIDs.count==1,let path=selectedPath else {return nil}
        let yaw=referenceGrid?.yaw ?? 0
        let near=poseReference.flatMap {$0.id==path.id && $0.yaw==yaw ? $0.angles:nil}
        return RotationPose.angles(simd_quatf(worldRotationBasis.transpose*poseBasis(path)),near:near)
    }

    private func refreshPoseReference() {
        if let path=selectedPath,let angles=worldPoseAngles {poseReference=(path.id,referenceGrid?.yaw ?? 0,angles)}
    }

    func absoluteDegrees(_ axis:TransformAxis)->Double? {
        guard let angles=worldPoseAngles,let index=rotationAxisIndex(axis) else {return nil}
        return Double(angles[index])*180/Double.pi
    }

    private func rotationAxisIndex(_ axis:TransformAxis)->Int? {
        switch axis {case .x:return 0;case .y:return 1;case .z:return 2;case .free:return nil}
    }

    func explainAbsoluteRotation() {status="绝对角度仅支持单个物体"}

    func setAbsoluteRotation(_ degrees:Double,axis:TransformAxis) {
        guard transformEnabled,transformKind == .rotate,degrees.isFinite,abs(degrees)<=180,
              let path=selectedPath,let index=rotationAxisIndex(axis),var angles=worldPoseAngles,
              let pivot=selectionCenter() else {return}
        if abs(RotationPose.wrap(angles[index]-Float(degrees*Double.pi/180)))<0.00001 {return}
        cancelDrawing(reason:"Absolute rotation")
        cancelAxisControl();cancelTransformPreview()
        let before=document
        angles[index]=Float(degrees*Double.pi/180)
        let target=simd_quatf(worldRotationBasis)*RotationPose.quaternion(angles)
        previewRotation(simd_normalize(target*simd_quatf(poseBasis(path)).inverse),before:before,pivot:pivot,ids:[path.id])
        if document != before {
            poseReference=(path.id,referenceGrid?.yaw ?? 0,angles)
            appendTransformStep(.pen(before,document,"对象变换"))
            renderPen(force:true)
        }
    }

}

private extension Brush {
    func hitSegment(at point:CGPoint)->CurveLocation? {
        guard let path=selectedPath else {return nil}
        if !virtualViewActive {guard let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.5 else {return nil}}
        return CurveInteraction.hit(path,screen:SIMD2(Float(point.x),Float(point.y)),project:{self.projectWorld($0).map {SIMD2(Float($0.x),Float($0.y))}},depth:{self.cameraDistance(to:$0) ?? .infinity},tolerance:12)
    }
    func selectSegment(_ segment:CurveLocation) {
        cancelDrawing(reason:"Select curve segment")
        selection=nil;selectedNodes=[];selectionRecency=[];lastActiveNode=nil
        multiSelect=false;selectedSurfaceID=nil;selectedFaceID=nil;editPickMode = .segments;selectedSegment=segment;status=nil;penDirty=true
        diagnostic("SELECT segment=\(segment.segment), t=\(segment.t); object retained")
    }
}

extension Brush {
    func canvasControlTouched() {
        // Do not publish unrelated state on every menu touch: it can invalidate the presenter.
        if brushContact != nil || freeTurn != nil || isTouching || eraserStart != nil || penContact != nil || anchorTouch != nil || blankTouch != nil || multiModifierActive {
            cancelDrawing(reason:"Control or multiple-finger touch")
        } else {penGesture.cancel()}
    }
    func setControlMenu(_ id:String,presented:Bool) {
        if presented {controlMenus.insert(id);canvasControlTouched()}else {controlMenus.remove(id)}
    }
    func traceInteraction(_ message:String) {
        diagnostic(message)
        guard diagnosticsEnabled else {return}
        interactionLines.append("\(String(format:"%.3f",ProcessInfo.processInfo.systemUptime)) \(message)")
        if interactionLines.count>320 {interactionLines.removeFirst(interactionLines.count-320)}
        try? FileManager.default.createDirectory(at:drawingCheckDirectory,withIntermediateDirectories:true)
        try? interactionLines.joined(separator:"\n").write(to:drawingCheckDirectory.appendingPathComponent("interaction-trace.txt"),atomically:true,encoding:.utf8)
    }
}

extension Brush {
    var gridWindowReadout:String {L10n.format("水平范围 %.0f × %.0f m，高 %.0f m",Double(latticeDisplay.extent),Double(latticeDisplay.extent),Double(latticeDisplay.height))}
    func moveGridDisplayNearMe() {
        guard let grid=referenceGrid,let frame=arView.session.currentFrame,case .normal=frame.camera.trackingState,ProcessInfo.processInfo.systemUptime-frame.timestamp<0.25 else {status="请先等待空间追踪恢复，再移动显示范围";return}
        var display=latticeDisplay;display.moveNear(frame.camera.transform.columns.3.xyz,reference:grid)
        latticeDisplay=display;gridWindowOutside=false;penDirty=true
        traceInteraction("GRID display only center=\(display.center), fixedOrigin=\(grid.origin), yaw=\(grid.yaw), pin=\(gridPinned), Snap unchanged")
    }
    func solidObject(_ p:BezierPath)->SolidDefinition? {
        if let cached=solidCache[p.id],cached.0==p {return cached.1}
        guard let value=try? SolidTopology.from(p) else {return nil}
        solidCache[p.id]=(p,value);return value
    }
    var selectedSolid:SolidDefinition? {selectedPath.flatMap {solidObject($0)}}
    var canSelectSurface:Bool {
        guard let p=selectedPath,p.closed,p.fill.enabled else {return false}
        return (p.construction==nil || solidObject(p) != nil) && penRenderer.geometry(for:p) != nil
    }
    var availablePickModes:[PathPickMode] {
        guard let path=selectedPath else {return []}
        return ObjectComponentAccess.modes(path,validFill:canSelectSurface)
    }
    var gridSnapWindowReadout:String {
        guard let grid=referenceGrid else {return L10n.text("Snap 仅吸附锚点；先校准参考格")}
        return L10n.format("Snap 间距 10 cm；有效范围仍以校准原点为中心，水平 %.0f × %.0f m，高度 ±%.1f m。移动显示窗口不改变吸附范围。",Double(grid.halfExtent*2),Double(grid.halfExtent*2),Double(grid.halfExtent))
    }
    func beginComponentEditing() {
        finishTransformMode()
        guard let path=selectedPath else {return}
        if path.preset != nil {pathEditing=true;setEditPickMode(.surface)}else {beginPathEditing();editPickMode = .points}
    }
    func pickModeReason(_ mode:PathPickMode)->String? {
        if availablePickModes.contains(mode) {return nil}
        if mode == .surface {return "没有可选的闭合 Fill 或逻辑面"}
        if selectedPath?.preset != nil {return "先转换为自由路径，再编辑锚点"}
        if selectedPath?.construction != nil {return "实体当前仅编辑逻辑面；点和路径段请恢复或编辑源轮廓"}
        return "路径没有可选的部件"
    }
    func setEditPickMode(_ mode:PathPickMode) {
        guard pathEditing,mode != editPickMode,pickModeReason(mode)==nil else {return}
        cancelDrawing(reason:"Edit component level changed")
        if multiSelect {multiSelect=false}
        selectedFaceID=nil;selectedSurfaceID=nil;selection=nil;selectedNodes=[];selectedSegment=nil
        selectionRecency=[];lastActiveNode=nil;addingAnchor=false;multiModifierActive=false
        editPickMode=mode;status=nil;penDirty=true
        cancelNativeTouch?()
    }
    private func hitSelectedSurface(at touch:CGPoint)->UUID? {
        pendingFaceID=nil
        guard let p=selectedPath,p.closed,p.fill.enabled,let ray=worldRay(at:touch) else {return nil}
        if let solid=solidObject(p),let hit=SolidTopology.hit(solid,origin:ray.0,ray:ray.1) {pendingFaceID=hit.0;return p.id}
        guard p.construction==nil,let mesh=penRenderer.geometry(for:p),FillGeometry.rayHit(mesh,origin:ray.0,direction:ray.1) != nil else {return nil}
        return p.id
    }
    private func selectSurface(_ id:UUID,faceID:Int?) {
        multiSelect=false;editPickMode = .surface;selection=nil;selectedNodes=[];selectionRecency=[];lastActiveNode=nil;selectedSegment=nil;selectedSurfaceID=id;selectedFaceID=faceID;status=nil;penDirty=true
        traceInteraction("SELECT component object=\(id), face=\(String(describing:faceID))")
    }

}

extension Brush {
    func chooseSelectionTool() {
        if tool != .select {tool = .select}
        cancelDrawing(reason:"Select tapped");cancelAxisControl();finishTransformMode(confirm:true)
        if modelingPreview != nil {cancelModeling()}
        switchObjectMode(.object,trigger:"Select tapped")
        selection=nil;selectedNodes=[];selectedSegment=nil;selectedSurfaceID=nil;selectedFaceID=nil;multiModifierActive=false
    }
    func switchObjectMode(_ mode:ObjectInteractionMode,trigger:String) {
        traceInteraction("MODE request trigger=\(trigger), from=\(objectMode.rawValue), to=\(mode.rawValue), touching=\(isTouching), preview=\(modelingPreview != nil)")
        guard mode != objectMode else {return}
        let beforeDocument=document,beforeHistory=history.count
        if mode == .edit,selectedPath==nil {status="请先选择对象再进入编辑模式";return}
        if mode == .edit {editPickMode = availablePickModes.first ?? .surface}
        objectMode=mode // Change level before cleanup renders; avoids reentering stale edit guards.
        cancelDrawing(reason:"Object mode changed")
        cancelAxisControl();finishTransformMode(confirm:true)
        if modelingPreview != nil {cancelModeling()}
        endAppearanceEdit()
        selectedFaceID=nil;pendingFaceID=nil;selectedSurfaceID=nil;pendingSurfaceID=nil;selectedSegment=nil;selection=nil;selectedNodes=[]
        selectionRecency=[];lastActiveNode=nil;multiModifierActive=false
        if multiSelect {multiSelect=false}
        if objectMultiSelect {objectMultiSelect=false}
        selectedObjects=Set([selectedObjectID].compactMap {$0})
        addingAnchor=false;anchorCandidate=nil;anchorTouch=nil;blankTouch=nil;pendingSegment=nil
        status=nil;penDirty=true
        cancelNativeTouch?()
        traceInteraction("MODE applied objectRetained=\(selectedObjectID != nil), mode=\(objectMode.rawValue), history=\(history.count), documentUnchanged=\(beforeDocument==document), historyDelta=\(history.count-beforeHistory)")
    }
    func requestObjectMode(_ mode:ObjectInteractionMode) {
        if tool == .select,objectMode==mode {return}
        if tool != .select {tool = .select}
        switchObjectMode(mode,trigger:"Visible mode switch")
    }
}

extension Brush {
    private func beginFaceExtrusion(_ solid:SolidDefinition,id:Int) {
        guard var path=selectedPath else {return}
        do {
            let preview=try SolidTopology.extrudeFace(solid,id:id,distance:0.1)
            path.preset=nil;path.construction = .solid(preview)
            try fitsExtrusionPreview(path,solid:preview)
            endAppearanceEdit();cancelDrawing(reason:"Region extrusion")
            faceSession=FaceSession(base:solid,id:id,distance:0.1);modelingPreview=path
            status=nil;penDirty=true;renderPen(force:true)
        } catch {status=(error as? SolidFailure)?.rawValue ?? SolidFailure.topology.rawValue}
    }
    private func sweepAxis(_ choice:SweepDirection,mesh:FillGeometry.Geometry)->SIMD3<Float> {
        switch choice {case .x:return SIMD3(1,0,0);case .y:return SIMD3(0,1,0);case .z:return SIMD3(0,0,1);case .normal:
            var sum=SIMD3<Float>.zero
            for i in stride(from:0,to:mesh.indices.count,by:3) {let a=mesh.vertices[Int(mesh.indices[i])],b=mesh.vertices[Int(mesh.indices[i+1])],c=mesh.vertices[Int(mesh.indices[i+2])];sum+=simd_cross(b-a,c-a)}
            return simd_length(sum)>0.00001 ? simd_normalize(sum):SIMD3(0,1,0)
        }
    }
    func sweepPreflight() -> [(choice:SweepDirection,reason:String?)] {
        guard needsSweepDirection,let source=selectedPath,let mesh=penRenderer.geometry(for:source) else {return []}
        let profile=SolidProfile(source)
        return SweepDirection.allCases.map {choice in
            do {
                let solid=try SolidTopology.sweep(mesh:mesh,direction:sweepAxis(choice,mesh:mesh),distance:0.2,source:profile)
                var candidate=source;candidate.preset=nil;candidate.construction = .solid(solid)
                try fitsExtrusionPreview(candidate,solid:solid)
                return (choice,nil)
            } catch {return (choice,(error as? SolidFailure)?.rawValue ?? SolidFailure.topology.rawValue)}
        }
    }
    private func beginSurfaceSweep(_ source:BezierPath,mesh:FillGeometry.Geometry,direction:SIMD3<Float>,directionChoice:SweepDirection?) {
        do {
            let profile=SolidProfile(source)
            let solid=try SolidTopology.sweep(mesh:mesh,direction:direction,distance:0.2,source:profile)
            var path=source;path.preset=nil;path.construction = .solid(solid)
            try fitsExtrusionPreview(path,solid:solid)
            endAppearanceEdit();cancelDrawing(reason:"Fill extrusion")
            sweepSession=SweepSession(mesh:mesh,source:profile,direction:direction,distance:0.2,allowsDirectionChange:directionChoice != nil)
            if let directionChoice {sweepDirectionChoice=directionChoice}
            modelingPreview=path;status=nil;penDirty=true;renderPen(force:true)
        } catch {status=(error as? SolidFailure)?.rawValue ?? SolidFailure.topology.rawValue}
    }
    func setSweepDirection(_ choice:SweepDirection) {
        guard var session=sweepSession,session.allowsDirectionChange,var path=modelingPreview else {return}
        do {
            let direction=sweepAxis(choice,mesh:session.mesh)
            let solid=try SolidTopology.sweep(mesh:session.mesh,direction:direction,distance:session.distance,source:session.source)
            path.construction = .solid(solid)
            try fitsExtrusionPreview(path,solid:solid)
            session.direction=direction;sweepSession=session;sweepDirectionChoice=choice;modelingPreview=path;status=nil;penDirty=true
        } catch {status=(error as? SolidFailure)?.rawValue ?? SolidFailure.direction.rawValue}
    }
    func restoreSolidSource() {
        endAppearanceEdit()
        guard let i=document.paths.firstIndex(where:{$0.id==selectedObjectID}),case .solid(let solid)=document.paths[i].construction,let source=solid.source else {return}
        requestObjectMode(.object)
        let before=document
        document.paths[i].construction=nil;document.paths[i].preset=source.preset;document.paths[i].nodes=source.nodes;document.paths[i].closed=source.closed;document.paths[i].finished=true;document.paths[i].curveStrength=source.curveStrength
        push(.pen(before,document,"恢复实体源路径"));propertyBefore=document;penDirty=true;renderPen(force:true)
    }
}

extension Brush {
    private func strokeRGBA(_ stroke:Stroke)->SIMD4<Float> {
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=1;stroke.color.getRed(&r,green:&g,blue:&b,alpha:&a)
        return SIMD4(Float(r),Float(g),Float(b),Float(a))
    }
    private func brushMaterial(_ color:UIColor)->any RealityKit.Material {
        if whiteModel {return whiteBrushMaterial}
        if materials[color]==nil {
            if materials.count>=Self.maxStrokes {materials.removeAll(keepingCapacity:true)}
            var vivid=PhysicallyBasedMaterial()
            vivid.baseColor = .init(tint:color)
            vivid.roughness = .init(floatLiteral:0.65)
            vivid.emissiveColor = .init(color:color)
            vivid.emissiveIntensity = 0.45
            materials[color]=(vivid,SimpleMaterial(color:color,roughness:0.65,isMetallic:false))
        }
        let pair=materials[color]!
        return strokeDisplay == .vivid ? pair.vivid:pair.lit
    }
    private func applyBrushDisplay() {
        for stroke in strokes {if var model=stroke.model.model {model.materials=[brushMaterial(stroke.color)];stroke.model.model=model}}
    }
    func chooseViewpoint(_ choice:ViewpointChoice) {
        cancelDrawing(reason:"Viewport changed");cancelAxisControl();cancelTransformPreview();endAppearanceEdit()
        if modelingPreview != nil {cancelModeling()}
        let wasVirtual=virtualViewActive
        if choice != .ar,!wasVirtual {savedViewportTool=tool;if tool != .select {tool = .select}}
        viewpoint=choice
        if choice == .ar {
            modelViewport.view.isHidden=true;modelViewport.clear()
            if wasVirtual,savedViewportTool != .select {tool=savedViewportTool}
            status=nil
        } else {
            modelCamera.viewpoint=choice;modelCamera.projection=viewProjection
            var points:[SIMD3<Float>]=[]
            let targets=effectiveObjectIDs.count>1 ? document.paths.filter {effectiveObjectIDs.contains($0.id)}:(selectedPath.map {[$0]} ?? document.paths)
            for p in targets {points += penRenderer.geometry(for:p)?.vertices ?? p.nodes.map(\.position)}
            if selectedPath==nil {for stroke in strokes {points += stroke.retainedPoints}}
            if !points.isEmpty {
                let lo=points.reduce(SIMD3<Float>(repeating:.infinity)) {simd_min($0,$1)},hi=points.reduce(SIMD3<Float>(repeating:-.infinity)) {simd_max($0,$1)}
                modelCamera.center=(lo+hi)/2;modelCamera.radius=max(0.1,simd_length(hi-lo)/2)
            }
            let view=modelViewport.view;view.frame=arView.bounds;view.autoresizingMask=[.flexibleWidth,.flexibleHeight]
            if view.superview==nil {arView.addSubview(view)}
            view.isHidden=false;penRenderer.raiseOverlay(in:arView);arView.bringSubviewToFront(screenCursor)
            modelViewport.setCamera(modelCamera)
            traceInteraction("VIEWPORT native projection error=\(modelViewport.projectionError(modelCamera)) points")
            status="虚拟视角：手机动作不参与输入；可选择、变换和编辑，创作请返回 AR"
        }
        penDirty=true;renderPen(force:true);refreshPreview()
        traceInteraction("VIEWPORT viewpoint=\(choice.rawValue), projection=\(viewProjection.rawValue), white=\(whiteModel); document world transforms unchanged")
    }
    func setViewProjection(_ projection:ViewProjection) {
        guard virtualViewActive else {return}
        cancelDrawing(reason:"Projection changed");cancelAxisControl();cancelTransformPreview()
        viewProjection=projection;modelCamera.projection=projection;modelViewport.setCamera(modelCamera);penDirty=true
        traceInteraction("VIEWPORT projection=\(projection.rawValue), native projection error=\(modelViewport.projectionError(modelCamera)) points")
    }
    private func virtualTip()->SIMD3<Float>? {
        preview.isEnabled=false
        var point=transformPivot ?? selectedReference ?? modelCamera.center
        if isTouching,let start=touchStart,let current=touchCurrent {
            let base=cursorScreenStart ?? usableCanvasCenter,target=CGPoint(x:base.x+current.x-start.x,y:base.y+current.y-start.y)
            if let ray=modelCamera.ray(target,size:arView.bounds.size) {
                let plane=heldDepthPoint ?? point,normal = -modelCamera.transform(size:arView.bounds.size).columns.2.xyz,denom=simd_dot(ray.1,normal)
                if abs(denom)>0.00001 {let t=simd_dot(plane-ray.0,normal)/denom;if t>0 && t<1000 {point=ray.0+ray.1*t}}
            }
        }
        screenCursor.center=projectWorld(point) ?? usableCanvasCenter;screenCursor.isHidden=false;screenCursor.layer.borderColor=UIColor.systemGreen.cgColor
        return point.isFiniteVector ? point:nil
    }
}

extension Brush {
    private var gizmoDisplay:[ScreenGizmo] {
        guard transformEnabled,let pivot=transformPivot else {return []}
        return GizmoGeometry.make(pivot:pivot,basis:(axisControlActive || isTouching ? transformBasis:objectBasis()),kind:transformKind,cameraRight:activeCameraTransform.columns.0.xyz,project:{self.projectWorld($0)})
    }
    private func updateGizmo(_ point:CGPoint,force:Bool) {
        guard var gesture=gizmoDrag else {return}
        guard gesture.viewport==arView.bounds.size,gesture.orientation==arView.window?.windowScene?.effectiveGeometry.interfaceOrientation,axisControlActive else {gizmoDrag=nil;endAxisControl(commit:false);return}
        let value:Double
        if gesture.path.kind == .move {value=Double(gesture.path.movement(point,from:gesture.start))}
        else {let phase=gesture.path.nearest(point).phase;gesture.angle+=GizmoGeometry.angleDelta(gesture.last,phase);gesture.last=phase;value=Double(gesture.angle*180/Float.pi)}
        gizmoDrag=gesture;previewAxisControl(value,force:force,axisOverride:gesture.path.axis)
    }
}

