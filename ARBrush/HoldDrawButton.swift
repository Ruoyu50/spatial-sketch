import SwiftUI
import UIKit

/// Native touch-down/up/cancel delivery; a SwiftUI drag's onEnded is not guaranteed on cancellation.
struct HoldDrawButton: UIViewRepresentable {
    let isDrawing: Bool
    let begin: () -> Void
    let end: () -> Void

    func makeUIView(context: Context) -> DrawControl {
        let button = DrawControl(type: .system)
        button.accessibilityLabel = L10n.text("绘制")
        button.accessibilityHint = L10n.text("按住并移动手机绘制。使用 VoiceOver 时双击开始，再次双击结束。")
        button.layer.cornerRadius = 24
        return button
    }

    func updateUIView(_ button: DrawControl, context: Context) {
        button.accessibilityValue = isDrawing ? L10n.text("正在绘制") : L10n.text("已停止")
        button.onBegin = begin
        button.onEnd = end
        if !isDrawing { button.cancelHold() }
        button.setTitle(isDrawing ? L10n.text("松手") : L10n.text("绘制"), for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .caption1)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.backgroundColor = isDrawing ? .systemPink : .white
        button.setTitleColor(isDrawing ? .white : .black, for: .normal)
    }

    static func dismantleUIView(_ button: DrawControl, coordinator: ()) { button.cancelHold() }
}

final class DrawControl: UIButton {
    var onBegin: (() -> Void)?
    var onEnd: (() -> Void)?
    private var holding = false

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !holding else { return false }
        holding = true
        isHighlighted = true
        onBegin?()
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard bounds.contains(touch.location(in: self)) else {
            cancelHold()
            return false
        }
        return holding
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { cancelHold() }
    override func cancelTracking(with event: UIEvent?) { cancelHold() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { cancelHold() }
    }

    func cancelHold() {
        guard holding else { return }
        holding = false
        isHighlighted = false
        onEnd?()
    }

    override func accessibilityActivate() -> Bool {
        // VoiceOver activation toggles a continuous stroke; activate again to finish.
        if holding { cancelHold() } else { holding = true; onBegin?() }
        return true
    }
}
