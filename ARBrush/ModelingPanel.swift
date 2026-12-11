import SwiftUI

struct ModelingPanel:View {
    enum Mode {case create,transform,construction,background}
    @ObservedObject var brush:Brush
    let mode:Mode
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            switch mode {
            case .create:preset
            case .transform:transform
            case .construction:construction
            case .background:background
            }
        }
    }
    @ViewBuilder private var preset:some View {
        if let p=brush.modelingPreview?.preset {
            Picker(L10n.text("预设轮廓"),selection:Binding(get:{p.kind},set:{value in brush.updatePreset {$0.kind=value};if value == .polygon {brush.presetSquare=true}})) {
                ForEach(PresetKind.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}
            }
            Toggle(L10n.text("锁定宽高"),isOn:$brush.presetSquare).disabled(p.kind == .polygon).onChange(of:brush.presetSquare) {_,locked in if locked {brush.updatePreset {$0.height=$0.width}}}
            valueField("宽度 m",value:Binding(get:{Double(p.width)},set:{value in brush.updatePreset {$0.width=Float(value);if brush.presetSquare {$0.height=Float(value)}}}))
            Slider(value:Binding(get:{Double(p.width)},set:{value in brush.updatePreset {$0.width=Float(value);if brush.presetSquare {$0.height=Float(value)}}}),in:0.02...2)
            if !brush.presetSquare && p.kind != .polygon {valueField("高度 m",value:Binding(get:{Double(p.height)},set:{value in brush.updatePreset {$0.height=Float(value)}}))}
            if p.kind == .polygon {Stepper(L10n.format("边数 %ld",p.sides),value:Binding(get:{p.sides},set:{value in brush.updatePreset {$0.sides=value}}),in:3...12)}
            Picker(L10n.text("放置方向"),selection:$brush.presetDirection) {ForEach(PlacementDirection.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}
                .onChange(of:brush.presetDirection) {_,_ in brush.updatePresetDirection()}
            Stepper(L10n.text("平面内角度"),value:$brush.presetAngle,in:-180...180,step:1).onChange(of:brush.presetAngle) {_,_ in brush.updatePresetAngle()}
            Text(L10n.format("平面内角度 %.1f°",brush.presetAngle)).font(.caption)
            Text(L10n.text("下拉或关闭面板继续；不会确认或取消预览")).font(.caption)
        }
    }
    private var transform:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L10n.format("共同中心 · %ld 个对象",brush.objectGroupCount)).font(.caption)
            Toggle(L10n.text("对象多选"),isOn:$brush.objectMultiSelect)
            DisclosureGroup(L10n.text("对象列表")) {
                ForEach(Array(brush.selectableObjects.enumerated()),id:\.element.id) {index,p in
                    Button {brush.selectObjectFromList(p.id)} label: {HStack {Text(L10n.format("对象 %ld",index+1));Spacer();if brush.effectiveObjectIDs.contains(p.id) {Image(systemName:"checkmark.circle.fill")}}}
                }
            }
            Picker(L10n.text("变换"),selection:$brush.transformKind) {ForEach(TransformKind.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
            Picker(L10n.text("坐标空间"),selection:$brush.transformSpace) {ForEach(CoordinateSpace.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
            if brush.transformKind != .scale {
                Picker(L10n.text("轴向约束"),selection:$brush.transformAxis) {ForEach(TransformAxis.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
            }
            if brush.transformKind != .rotate {
                valueField(brush.transformKind == .move ? "距离 m" : "倍率 ×",value:$brush.transformValue)
                Button(L10n.text("预览数值")) {brush.previewNumericTransform()}
            }
        }
    }
    @ViewBuilder private var construction:some View {
        if let path=brush.modelingPreview {
            if brush.isExtrusionPreview {
                valueField("挤出距离 m",value:Binding(get:{brush.extrusionValue},set:{brush.updateExtrusion(Float($0))}))
                if brush.isSurfaceSweep {Picker(L10n.text("定向挤出方向"),selection:Binding(get:{brush.sweepDirectionChoice},set:{brush.setSweepDirection($0)})) {ForEach(SweepDirection.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}}
                Text(L10n.text(brush.isRegionFacePreview ? "区域挤出沿选中面朝外，保留之前的几何。":"平移并封边；距离可为正或负，不能为零。")).font(.caption)
            } else if case .loft(let loft)=path.construction {
                Stepper(L10n.format("起点对应偏移 %ld",loft.offset),value:Binding(get:{loft.offset},set:{value in brush.updateLoft {$0.offset=value}}),in:-12...12)
                Stepper(L10n.format("过渡分段 %ld",loft.steps),value:Binding(get:{loft.steps},set:{value in brush.updateLoft {$0.steps=value}}),in:1...6)
                Toggle(L10n.text("封端"),isOn:Binding(get:{loft.caps},set:{value in brush.updateLoft {$0.caps=value}}))
                Toggle(L10n.text("显示源轮廓"),isOn:Binding(get:{loft.showSources},set:{value in brush.updateLoft {$0.showSources=value}}))
                Button(L10n.text("从源轮廓更新快照")) {brush.refreshLoftSources()}
                Text(L10n.text("两平行截面之间线性插值，不保证最小曲面。源轮廓保留；结果使用确认时快照，可显式更新。")).font(.caption)
            }
        }
    }
    private var background:some View {
        VStack(alignment:.leading,spacing:12) {
            Picker(L10n.text("背景"),selection:$brush.backgroundMode) {ForEach(BackgroundMode.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
            Text(L10n.text("工作室隐藏相机图像并停用真实环境遮挡，但继续 AR 追踪。视觉无限不代表穿墙后仍能可靠定位。")).font(.caption)
        }
    }
    private func valueField(_ key:String,value:Binding<Double>)->some View {
        HStack {Text(L10n.text(key));TextField(L10n.text(key),value:value,format:.number.precision(.fractionLength(0...3))).textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)}
    }
}
