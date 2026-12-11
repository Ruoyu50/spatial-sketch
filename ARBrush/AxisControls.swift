import SwiftUI
import UIKit

/// Native touch tracking holds the axis and its scroll container until release.
private final class AxisTouchControl:UIControl {
    let face=UILabel()
    var begin:(()->Void)?,move:((CGPoint,CGSize)->Void)?,end:((CGPoint,CGSize)->Void)?,cancel:((String)->Void)?
    var adjust:((Int)->Void)?
    private weak var tracked:UITouch?
    private var start=CGPoint.zero,windowSize=CGSize.zero
    private var scrollLocks:[(UIScrollView,Bool)]=[]
    override init(frame:CGRect) {
        super.init(frame:frame);isMultipleTouchEnabled=true;isAccessibilityElement=true
        face.textAlignment = .center;face.font = .preferredFont(forTextStyle:.headline);face.adjustsFontForContentSizeCategory=true
        face.layer.cornerRadius=18;face.layer.masksToBounds=true;addSubview(face)
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) has not been implemented")}
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window==nil {abort("Axis removed from window")}
        var parent=superview
        while let view=parent {
            if let scroll=view as? UIScrollView {scroll.delaysContentTouches=false;scroll.canCancelContentTouches=false}
            parent=view.superview
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews();face.frame=CGRect(x:(bounds.width-36)/2,y:(bounds.height-36)/2,width:36,height:36)
        // Feedback/layout size is not a cancellation condition. Only the real viewport is.
        if tracked != nil,window?.bounds.size != windowSize {abort("Window viewport changed")}
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        let active=event?.allTouches?.filter {$0.phase != .ended && $0.phase != .cancelled}.count ?? touches.count
        guard tracked==nil,touches.count==1,active==1,let touch=touches.first else {abort("Multiple axis touches");return}
        tracked=touch;start=touch.location(in:window);windowSize=window?.bounds.size ?? .zero
        var parent=superview
        while let view=parent {
            if let scroll=view as? UIScrollView {scrollLocks.append((scroll,scroll.isScrollEnabled));scroll.isScrollEnabled=false}
            parent=view.superview
        }
        begin?()
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let touch=tracked else {return}
        if (event?.allTouches?.filter {$0.phase != .ended && $0.phase != .cancelled}.count ?? 1)>1 {abort("Multiple fingers during axis drag");return}
        if window?.bounds.size != windowSize {abort("Window viewport changed");return}
        let p=touch.location(in:window);move?(p,CGSize(width:p.x-start.x,height:p.y-start.y))
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
        guard let touch=tracked,touches.contains(touch) else {return}
        let p=touch.location(in:window);tracked=nil;unlockScroll();end?(p,CGSize(width:p.x-start.x,height:p.y-start.y))
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {abort("UIKit cancelled axis touch")}
    private func unlockScroll() {for (scroll,enabled) in scrollLocks {scroll.isScrollEnabled=enabled};scrollLocks=[]}
    func abort(_ reason:String) {if tracked != nil {tracked=nil;unlockScroll();cancel?(reason)}}
    override func accessibilityIncrement() {adjust?(1)}
    override func accessibilityDecrement() {adjust?(-1)}
    override func accessibilityActivate()->Bool {begin?();cancel?("Accessibility axis selection");return true}
}
private struct AxisCircle:UIViewRepresentable {
    var axis:TransformAxis,selected:Bool,kind:TransformKind,value:String
    var onBegin:()->Void,onMove:(CGPoint,CGSize)->Void,onEnd:(CGPoint,CGSize)->Void,onCancel:(String)->Void,onAdjust:(Int)->Void
    func makeUIView(context:Context)->AxisTouchControl {AxisTouchControl()}
    func updateUIView(_ view:AxisTouchControl,context:Context) {
        let color:UIColor=axis == .free ? .systemPurple:axis == .x ? .systemRed:axis == .y ? .systemGreen:.systemBlue
        view.face.text=axis == .free ? "":axis.rawValue;view.face.textColor=selected ? .white:color
        view.face.backgroundColor=selected ? color:color.withAlphaComponent(0.16)
        view.face.layer.borderColor=color.cgColor;view.face.layer.borderWidth=selected ? 3:1
        view.accessibilityLabel=axis == .free ? L10n.text("等比缩放"):L10n.format("%@ 轴",axis.rawValue)
        view.accessibilityHint=L10n.text(kind == .rotate ? "上下拖动旋转，左滑选常用角度，长按输入绝对角度。":kind == .move ? "按住上下拖动沿轴移动，单位米":"按住上下拖动调整倍率，没有轴向限制")
        view.accessibilityValue=selected ? value:L10n.text("未选择")
        view.accessibilityTraits=selected ? [.button,.adjustable,.selected]:[.button,.adjustable]
        view.begin=onBegin;view.move=onMove;view.end=onEnd;view.cancel=onCancel;view.adjust=onAdjust
    }
    static func dismantleUIView(_ view:AxisTouchControl,coordinator:()) {view.abort("SwiftUI dismantled axis control")}
}
/// Hit-blocking background with no recognizer competing with child buttons or menus.
struct ControlTouchShield:UIViewRepresentable {
    func makeUIView(context:Context)->UIView {let v=UIView();v.backgroundColor = .clear;v.isAccessibilityElement=false;return v}
    func updateUIView(_ view:UIView,context:Context) {}
}
struct AxisControls: View {
    @ObservedObject var brush: Brush
    @Environment(\.scenePhase) private var scenePhase
    @State private var decision = AxisDragDecision()
    @State private var heldAxis: TransformAxis?
    @State private var popup: AnglePopup?
    @State private var holdTask: Task<Void, Never>?
    @State private var digits = ""
    @State private var axisViewport = CGSize.zero
    @State private var axisOrientation: UIInterfaceOrientation?
    private let angles = [-180, -90, -45, -30, 0, 30, 45, 90, 180]

    private struct AnglePopup: Equatable {
        let axis: TransformAxis
        let precise: Bool
    }

    var body: some View {
        VStack(spacing: 2) {
            if brush.transformKind == .rotate {
                let phone = brush.freeRotationInput == .phone
                Button { brush.toggleFreeRotationInput() } label: {
                    VStack(spacing: 0) {
                        Image(systemName: phone ? "iphone" : "hand.point.up.left")
                            .font(.system(size: 17))
                        Text(L10n.text(brush.freeRotationInput.rawValue)).font(.caption2)
                    }.frame(width: 40, height: 40)
                        .background(brush.phoneRotationActive ? Color.green : phone ? Color.indigo : Color.accentColor, in: Circle())
                        .foregroundStyle(Color.white)
                        .frame(width: 52, height: 52).contentShape(Rectangle())
                }
                .accessibilityValue(L10n.text(brush.freeRotationInput.rawValue))
                .accessibilityHint(L10n.text(brush.phoneRotationRestriction ?? "切换手指和手机旋转"))
                .accessibilityAddTraits(.isSelected)
            }
            if brush.transformKind == .scale {
                axisCircle(.free).overlay { Image(systemName: "arrow.up.left.and.arrow.down.right").allowsHitTesting(false) }
            } else {
                ForEach([TransformAxis.x, .y, .z], id: \.self) { axisCircle($0) }
            }
            if brush.transformKind == .move {
                Button { abort(); brush.transformAxis = .free } label: {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").frame(width: 52, height: 44)
                }.accessibilityLabel(L10n.text("自由"))
            }
            if brush.transformKind != .rotate || brush.effectiveObjectIDs.count != 1 {
                Text(brush.axisFeedback).font(.caption2.monospacedDigit()).frame(minWidth: 58, minHeight: 32)
            } else {
                VStack(spacing: 1) {
                    Text(L10n.text("世界姿态"))
                    ForEach([TransformAxis.x, .y, .z], id: \.self) { axis in
                        if let value = brush.absoluteDegrees(axis) {
                            Text(L10n.format("%@ %.1f°", axis.rawValue, value))
                        }
                    }
                }.font(.caption2.monospacedDigit()).frame(width: 58)
            }
        }
        .onChange(of: popup) { _, value in brush.setControlMenu("axis angles", presented: value != nil) }
        .onChange(of: brush.transformKind) { _, _ in abort() }
        .onChange(of: brush.transformSpace) { _, _ in abort() }
        .onChange(of: brush.axisControlActive) { _, active in if !active && heldAxis != nil { abort() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { abort() } }
        .onDisappear { abort(); brush.setControlMenu("axis angles", presented: false) }
    }

    private func axisCircle(_ axis: TransformAxis) -> some View {
        AxisCircle(axis: axis, selected: brush.transformKind == .scale || brush.transformAxis == axis,
                   kind: brush.transformKind, value: brush.axisFeedback,
                   onBegin: { begin(axis) }, onMove: { _, delta in move(delta) },
                   onEnd: { _, delta in finish(delta) }, onCancel: { _ in if heldAxis != nil { abort() } },
                   onAdjust: { adjust(axis, $0) })
            .frame(width: 52, height: 52)
            .popover(isPresented: Binding(get: { popup?.axis == axis }, set: { if !$0 && popup?.axis == axis { popup = nil } }), arrowEdge: .trailing) {
                if let popup, popup.axis == axis {
                    anglePanel(popup).presentationCompactAdaptation(.popover)
                }
            }
    }

    private func anglePanel(_ popup: AnglePopup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.format("%@ 轴 · 世界绝对角度", popup.axis.rawValue)).font(.headline)
            if popup.precise {
                TextField("−180…180°", text: $digits).keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(L10n.text("世界绝对角度"))
                Button(L10n.text("确认")) {
                    if let value = typedDegrees { apply(value, axis: popup.axis) }
                }.disabled(typedDegrees == nil).buttonStyle(.borderedProminent)
            } else {
                ScrollView {
                    VStack { ForEach(angles, id: \.self) { number in
                        Button { apply(Double(number), axis: popup.axis) } label: {
                            Text("\(number)°").monospacedDigit().frame(maxWidth: .infinity, minHeight: 44)
                        }
                    } }
                }.frame(height: min(245, max(100, brush.axisMenuSafeRect.height - 180)))
            }
            Button(L10n.text("取消"), role: .cancel) { self.popup = nil }.frame(minHeight: 44)
        }.padding(12).frame(width: min(225, max(180, brush.axisMenuSafeRect.width - 24)))
    }

    private var typedDegrees: Double? {
        guard let value = Double(digits.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")),
              value.isFinite, abs(value) <= 180 else { return nil }
        return value
    }

    private func begin(_ axis: TransformAxis) {
        abort()
        decision = AxisDragDecision()
        axisViewport = brush.arView.bounds.size
        axisOrientation = brush.arView.window?.windowScene?.effectiveGeometry.interfaceOrientation
        brush.beginAxisControl(axis)
        guard brush.axisControlActive else { return }
        heldAxis = axis
        if brush.transformKind == .rotate {
            holdTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(520)) } catch { return }
                guard heldAxis == axis, decision.phase == .undecided, viewportMatches else { return }
                heldAxis = nil
                brush.endAxisControl(commit: false)
                openAngle(axis, precise: true)
            }
        }
    }

    private var viewportMatches: Bool {
        axisViewport == brush.arView.bounds.size &&
        axisOrientation == brush.arView.window?.windowScene?.effectiveGeometry.interfaceOrientation
    }

    private func move(_ delta: CGSize) {
        guard let axis = heldAxis else { return }
        guard viewportMatches else { abort(); return }
        if hypot(delta.width, delta.height) >= 5 { holdTask?.cancel() }
        let phase = decision.update(dx: delta.width, dy: delta.height, rotation: brush.transformKind == .rotate)
        if phase == .shortcuts {
            heldAxis = nil
            brush.endAxisControl(commit: false)
            openAngle(axis, precise: false)
        } else if phase == .continuous {
            brush.previewAxisControl(AxisDragDecision.value(dy: delta.height, kind: brush.transformKind))
        }
    }

    private func finish(_ delta: CGSize) {
        move(delta)
        guard heldAxis != nil else { return }
        heldAxis = nil
        holdTask?.cancel()
        let continuous = decision.phase == .continuous
        if continuous {
            brush.previewAxisControl(AxisDragDecision.value(dy: delta.height, kind: brush.transformKind), force: true)
        }
        brush.endAxisControl(commit: continuous)
    }

    private func openAngle(_ axis: TransformAxis, precise: Bool) {
        guard let current = brush.absoluteDegrees(axis) else {
            brush.explainAbsoluteRotation()
            return
        }
        digits = String(format: "%.1f", current)
        popup = AnglePopup(axis: axis, precise: precise)
    }

    private func abort() {
        holdTask?.cancel()
        holdTask = nil
        if heldAxis != nil {
            heldAxis = nil
            brush.endAxisControl(commit: false)
        }
        popup = nil
    }

    private func apply(_ value: Double, axis: TransformAxis) {
        popup = nil
        brush.setAbsoluteRotation(value, axis: axis)
    }

    private func adjust(_ axis: TransformAxis, _ direction: Int) {
        brush.beginAxisControl(axis)
        let value = brush.transformKind == .rotate ? Double(direction) * 5 :
            brush.transformKind == .move ? Double(direction) * 0.01 : pow(1.05, Double(direction))
        brush.previewAxisControl(value, force: true)
        brush.endAxisControl(commit: true)
    }
}
