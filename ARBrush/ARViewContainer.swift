import RealityKit
import SwiftUI
import UIKit

struct ARViewContainer: UIViewRepresentable {
    let brush: Brush
    func makeUIView(context: Context) -> CanvasTouchHost { CanvasTouchHost(brush: brush) }
    func updateUIView(_ uiView: CanvasTouchHost, context: Context) {}
    static func dismantleUIView(_ uiView: CanvasTouchHost, coordinator: ()) { uiView.detach() }
}

/// Observe the window so a second finger on a toolbar also cancels a canvas stroke.
/// Only a first direct touch hit-tested into ARView may START drawing.
final class CanvasTouchHost: UIView {
    private let brush: Brush
    private weak var observedWindow: UIWindow?
    private var hold: CanvasHoldGesture!
    init(brush: Brush) {
        self.brush = brush
        super.init(frame: .zero)
        brush.arView.frame = bounds
        brush.arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(brush.arView)
        hold = CanvasHoldGesture(target: self, action: #selector(changed(_:)))
        hold.canvas = brush.arView
        hold.cancelsTouchesInView = false
        hold.delaysTouchesBegan = false
        hold.delaysTouchesEnded = false
        hold.delegate = hold
        hold.canvasInputAllowed = { [weak brush] in !(brush?.controlMenuPresented ?? true) }
        hold.captureBrushDrag = { [weak brush] in brush?.tool == .brush }
        hold.brushTrace = { [weak brush] event in brush?.traceBrushInput("touch",event) }
        hold.cancelPending = { [weak brush] in brush?.canvasControlTouched() }
        hold.rotationPairCanStart = { [weak brush] in brush?.canStartFingerPair ?? false }
        hold.rotationPairAllowed = { [weak brush] in brush?.acceptsRotationPair ?? false }
        hold.modifierAllowed = { [weak brush] point in brush?.canBeginModifier(at:point) ?? false }
        hold.modifierTap = { [weak brush] point in brush?.toggleAnchor(at:point) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if observedWindow !== window {
            detach()
            observedWindow = window
            window?.addGestureRecognizer(hold)
            brush.liveTouchLocation = { [weak hold] in hold?.currentLocation }
            brush.cancelNativeTouch = { [weak hold] in hold?.isEnabled=false;hold?.isEnabled=true }
        }
    }
    func detach() {
        brush.cancelDrawing(reason: "Canvas detached")
        observedWindow?.removeGestureRecognizer(hold)
        observedWindow = nil
        brush.liveTouchLocation = nil
        brush.cancelNativeTouch = nil
        brush.endMultiModifier()
    }
    @objc private func changed(_ gesture: CanvasHoldGesture) {
        if gesture.isModifier {
            switch gesture.state {
            case .began: brush.beginMultiModifier()
            case .ended:
                brush.endMultiModifier()
                if !gesture.usedModifier && gesture.primaryTravel<=8 {brush.clearCanvasSelection()}
            case .cancelled,.failed: brush.endMultiModifier()
            default: break
            }
            return
        }
        switch gesture.state {
        case .began:
            if let second=gesture.secondPoint {brush.beginFingerPair(at:gesture.point,second:second)}
            else {brush.beginDrawing(at: gesture.point)}
        case .changed:
            if brush.acceptsRotationPair {brush.sampleFreeFingers(gesture.point,second:gesture.secondPoint)}
            else {brush.moveDrawing(to: gesture.point)}
        case .ended:
            if brush.acceptsRotationPair {brush.sampleFreeFingers(gesture.point,second:nil)}
            brush.releaseDrawing(at: gesture.point)
        case .cancelled, .failed: brush.cancelDrawing(reason: gesture.endReason)
        default: break
        }
    }
}

final class CanvasHoldGesture: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var canvas: UIView?
    private weak var tracked: UITouch?
    private weak var secondary: UITouch?
    private var secondaryStart = CGPoint.zero
    private(set) var isModifier = false
    private(set) var usedModifier=false
    private(set) var primaryTravel:CGFloat=0
    private var primaryStart=CGPoint.zero
    var captureBrushDrag:(()->Bool)?
    var brushTrace:((String)->Void)?
    private var ownsBrushDrag=false
    var canvasInputAllowed:(()->Bool)?
    var cancelPending:(()->Void)?
    var rotationPairCanStart: (() -> Bool)?
    var rotationPairAllowed: (() -> Bool)?
    private var rotatingPair=false
    var secondPoint:CGPoint? {
        guard rotatingPair,let canvas else {return nil}
        return secondary?.location(in:canvas)
    }
    var modifierAllowed: ((CGPoint)->Bool)?
    var modifierTap: ((CGPoint)->Void)?
    var currentLocation: CGPoint? {
        guard let tracked, let canvas else { return nil }
        return tracked.location(in: canvas)
    }
    private(set) var point = CGPoint.zero
    private(set) var endReason = "Touch cancelled"
    private func isCanvas(_ touch: UITouch, event: UIEvent) -> Bool {
        guard let canvas, let window = canvas.window,
              canvas.bounds.contains(touch.location(in: canvas)),
              let hit = window.hitTest(touch.location(in: window), with: event) else { return false }
        return hit === canvas || hit.isDescendant(of: canvas)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let active = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? 0
        if tracked==nil,active==2,touches.count==2,rotationPairCanStart?()==true,let canvas,
           touches.allSatisfy({$0.type == .direct && isCanvas($0,event:event)}) {
            let pair=Array(touches)
            tracked=pair[0];secondary=pair[1];rotatingPair=true;point=pair[0].location(in:canvas)
            state = .began
            return
        }
        if let primary=tracked,rotationPairAllowed?()==true,active==2,secondary==nil,
           touches.count==1,let touch=touches.first,touch.type == .direct,isCanvas(touch,event:event),let canvas {
            secondary=touch;rotatingPair=true;point=primary.location(in:canvas);state = .changed
            return
        }
        if tracked != nil,isModifier,active==2,secondary==nil,touches.count==1,let touch=touches.first,
           isCanvas(touch,event:event),let canvas {
            secondary=touch;secondaryStart=touch.location(in:canvas);usedModifier=true;return
        }
        guard tracked == nil, active == 1, touches.count == 1, let touch = touches.first else {
            cancelPending?()
            endReason = "Multiple fingers intervened"
            state = tracked == nil ? .failed : .cancelled
            return
        }
        guard touch.type == .direct, isCanvas(touch, event: event), let canvas else { cancelPending?();state = .failed; return }
        tracked = touch
        ownsBrushDrag=captureBrushDrag?()==true
        if ownsBrushDrag {brushTrace?("canvas began")}
        point = touch.location(in: canvas)
        primaryStart=point;primaryTravel=0
        isModifier = modifierAllowed?(point) ?? false
        state = .began
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, let canvas else { return }
        guard (ownsBrushDrag || isCanvas(touch,event:event)),(!rotatingPair || secondary.map {isCanvas($0,event:event)} == true) else {
            endReason = "Finger entered controls or left canvas"; state = .cancelled; return
        }
        point = touch.location(in: canvas)
        primaryTravel=max(primaryTravel,hypot(point.x-primaryStart.x,point.y-primaryStart.y))
        if ownsBrushDrag {brushTrace?("canvas moved")}
        state = .changed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if rotatingPair,let primary=tracked,let other=secondary,let canvas,
           touches.contains(primary) || touches.contains(other) {
            let survivor=touches.contains(primary) ? other:primary
            secondary=nil;rotatingPair=false
            guard isCanvas(survivor,event:event) else {endReason="Release outside canvas";state = .cancelled;return}
            point=survivor.location(in:canvas)
            if touches.contains(primary) && touches.contains(other) {state = .ended}
            else {tracked=survivor;state = .changed}
            return
        }
        if isModifier,let second=secondary,touches.contains(second),let canvas {
            let p=second.location(in:canvas)
            if let primary=tracked,primary.phase != .ended,primary.phase != .cancelled,
               hypot(p.x-secondaryStart.x,p.y-secondaryStart.y)<=12,isCanvas(second,event:event) {modifierTap?(p)}
            secondary=nil
            if tracked.map({touches.contains($0)}) != true {return}
        }
        guard let touch = tracked, touches.contains(touch), let canvas else { return }
        guard ownsBrushDrag || isCanvas(touch, event: event) else {
            endReason = "Release outside canvas"; state = .cancelled; return
        }
        point = touch.location(in: canvas)
        primaryTravel=max(primaryTravel,hypot(point.x-primaryStart.x,point.y-primaryStart.y))
        if ownsBrushDrag {brushTrace?("canvas ended")}
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        endReason = "UIKit touch cancellation"; state = .cancelled
    }
    override func reset() { tracked = nil; secondary=nil;ownsBrushDrag=false;rotatingPair=false;isModifier=false;usedModifier=false;primaryTravel=0;endReason = "Touch cancelled"; super.reset() }
    // Noncanvas UI is excluded before recognition, including popover/menu buttons.
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldReceive touch:UITouch)->Bool {
        if tracked != nil {return true} // Keep detecting second fingers during actual canvas input.
        guard canvasInputAllowed?() ?? true else {if captureBrushDrag?()==true {brushTrace?("rejected: menu open")};cancelPending?();return false}
        guard let canvas,let view=touch.view,view === canvas || view.isDescendant(of:canvas) else {if captureBrushDrag?()==true {brushTrace?("rejected: hit outside canvas")};cancelPending?();return false}
        return true
    }
    override func canPrevent(_ preventedGestureRecognizer:UIGestureRecognizer)->Bool {false}
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}
