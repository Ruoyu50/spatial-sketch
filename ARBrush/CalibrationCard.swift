import SwiftUI

struct CalibrationCard: View {
    @ObservedObject var brush: Brush

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.text(brush.calibrationStep == .floor ? "1. 参考高度" : "2. 参考朝向")).font(.subheadline.bold())
                Spacer()
                Button(L10n.text("取消")) { brush.cancelCalibration() }
            }
            switch brush.calibrationStep {
            case .floor:
                Text(L10n.text(brush.floorObservationLabel)).font(.caption)
                HStack {
                    Text(L10n.text("地面高度 m"))
                    TextField("m", value: $brush.gridHeight, format: .number.precision(.fractionLength(0...3)))
                        .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)
                }
                HStack {
                    Button(L10n.text("使用稳定水平面")) { brush.useDetectedCalibrationHeight() }
                        .disabled(!brush.stableGroundAvailable)
                    Spacer()
                    Button(L10n.text("下一步")) { brush.confirmCalibrationFloor() }
                        .disabled(brush.calibrationPreview == nil)
                }
            case .heading:
                HStack {
                    Button(L10n.text("采用稳定墙面朝向")) { brush.applyStableWallHeading() }.disabled(!brush.stableWallAvailable)
                    Button(L10n.text("沿视线手动对齐")) { brush.aimCalibrationHeading() }
                }
                Stepper(L10n.format("水平朝向 %.1f°", brush.gridYaw), value: $brush.gridYaw, in: -360...360, step: 1)
                HStack {
                    Button(L10n.text("返回高度")) { brush.returnToCalibrationFloor() }
                    Spacer()
                    Button(L10n.text("完成校准")) { brush.finishCalibration() }
                        .buttonStyle(.borderedProminent).disabled(brush.calibrationPreview == nil)
                }
            }
        }.font(.subheadline)
    }
}
