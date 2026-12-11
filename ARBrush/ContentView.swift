import SwiftUI

private struct CanvasHUDFrames:PreferenceKey {
    static let defaultValue:[String:CGRect]=[:]
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {value.merge(nextValue(),uniquingKeysWith:{$1})}
}
struct ContentView: View {
    @StateObject private var brush = Brush()
    @StateObject private var localization = AppLocalization.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var panel: Panel?
    @State private var confirmClear = false
    @State private var clickMenu:ClickMenu?
    private enum ClickMenu:String {case create,space,more,extrudeMethod}
    @State private var sweepOptions:[(choice:SweepDirection,reason:String?)]=[]
    @State private var confirmConversion=false
    @State private var confirmRestoreSource=false
    private enum Panel: String,Identifiable {
        case tool,object,guides,create,transform,construction,background,objects,viewport,sweepDirection
        var id:String {rawValue}
        var title:String {
            switch self {case .sweepDirection:return "定向挤出方向";case .tool:return "工具";case .object:return "对象属性";case .guides:return "指引与吸附";case .create:return "轮廓参数";case .transform:return "变换";case .construction:return "挤出 / 放样参数";case .background:return "背景";case .objects:return "多选对象";case .viewport:return "视口与显示"}
        }
    }
    private let colors: [UIColor] = [.systemPink,.systemYellow,.systemGreen,.systemCyan,.white]
    var body: some View {
        ARViewContainer(brush:brush).ignoresSafeArea()
            .onChange(of:clickMenu) {_,value in brush.setControlMenu("ordinary",presented:value != nil)}
            .onChange(of:scenePhase) {_,phase in brush.setSessionActive(phase == .active)}
            .onAppear {brush.setSessionActive(scenePhase == .active)}
            .onDisappear {brush.setSessionActive(false)}
            .safeAreaInset(edge:.top,spacing:0) {
                HStack {
                    VStack(alignment:.leading,spacing:2) {
                        Text(L10n.text(brush.calibrationVisible ? "校准参考空间":brush.operationTitle)).font(.caption.bold())
                        if !brush.referenceCalibrated && !brush.calibrationVisible {Text(L10n.text("参考空间未校准")).font(.caption2)}
                        Text(L10n.text(brush.phoneRotationActive ? "手机旋转已激活，松手固定":(brush.status ?? brush.snapReadout ?? brush.fillFeedback ?? (brush.tool == .select && brush.selectedPath == nil ? "请先选择对象再进入编辑模式":brush.selectionLevel)))).font(.caption).fixedSize(horizontal:false,vertical:true)
                        if brush.isTouching || brush.tool == .pen {Text(brush.depthReadout).font(.caption2.monospacedDigit())}
                    }
                    Spacer(minLength:4)
                    Button(L10n.text("校准")) {brush.beginRoomCalibration()}.font(.caption).disabled(brush.calibrationVisible)
                    if brush.tool == .brush,!brush.calibrationVisible {
                        Button(L10n.text("回中")) {brush.recenterBrush()}.font(.caption)
                    }
                    Button(L10n.text(brush.viewpoint.rawValue)) {open(.viewport)}.font(.caption)
                    if !brush.calibrationVisible && brush.showReferenceGrid && brush.gridWindowOutside {Button(L10n.text("网格移到附近")) {brush.moveGridDisplayNearMe()}.font(.caption)}
                    Button(L10n.text("指引"),systemImage:"viewfinder") {open(.guides)}.font(.caption)
                }.padding(10).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:14))
                    .background {ControlTouchShield()}
                    .padding(.horizontal,12)
                    .background(GeometryReader {proxy in Color.clear.preference(key:CanvasHUDFrames.self,value:["top":proxy.frame(in:.global)])})
            }
            .safeAreaInset(edge:.bottom,spacing:0) {toolbar.background(GeometryReader {proxy in Color.clear.preference(key:CanvasHUDFrames.self,value:["bottom":proxy.frame(in:.global)])})}
            .overlay(alignment:.trailing) {
                if !brush.calibrationVisible,brush.modelingPreview==nil {
                    // One stable control tree: no ViewThatFits branch can dismantle a live axis.
                    ScrollView(.vertical,showsIndicators:false) {objectRail}
                        .frame(width:66).frame(maxHeight:max(120,brush.axisMenuSafeRect.height-brush.hudTop-brush.hudBottom-12))
                        .padding(.trailing,8).background(GeometryReader {proxy in Color.clear.preference(key:CanvasHUDFrames.self,value:["rail":proxy.frame(in:.global)])})
                }
            }
            .onPreferenceChange(CanvasHUDFrames.self) {frames in brush.hudFrames=frames;brush.hudTop=frames["top"]?.height ?? 70;brush.hudBottom=frames["bottom"]?.height ?? 80}
            .sheet(item:$panel) {kind in
                NavigationStack {
                    ScrollView {VStack(alignment:.leading,spacing:14) {panelContent(kind)}.frame(maxWidth:.infinity,alignment:.leading).padding()}.scrollBounceBehavior(.basedOnSize)
                        .navigationTitle(L10n.text(kind.title))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {ToolbarItem(placement:.cancellationAction) {Button {panel=nil} label:{Image(systemName:"xmark").frame(width:44,height:44)}.accessibilityLabel(L10n.text("关闭面板"))}}
                }.presentationDetents([.height(320),.large]).presentationContentInteraction(.scrolls).presentationDragIndicator(.visible)
                    .onDisappear {brush.endAppearanceEdit()}
            }
            .environment(\.locale,Locale(identifier:localization.language))
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)) {_ in localization.refreshSystemLanguage()}
            .confirmationDialog(L10n.text("转换为自由路径后可编辑锚点，原预设参数将被替代。转换可撤销。"),isPresented:$confirmConversion,titleVisibility:.visible) {
                Button(L10n.text("转换并继续")) {brush.convertPresetToPath();brush.beginPathEditing();brush.setEditPickMode(.points)}
                Button(L10n.text("取消"),role:.cancel) {}
            }
            .confirmationDialog(L10n.text("恢复源路径会替换当前实体，可撤销。"),isPresented:$confirmRestoreSource,titleVisibility:.visible) {
                Button(L10n.text("恢复源路径")) {brush.restoreSolidSource()}
                Button(L10n.text("取消"),role:.cancel) {}
            }
            .confirmationDialog(L10n.text("清除全部笔画和路径？此操作不能撤销。"),isPresented:$confirmClear,titleVisibility:.visible) {
                Button(L10n.text("清除全部"),role:.destructive) {brush.clear()}
            }
    }
    private func open(_ value:Panel) {brush.cancelDrawing(reason:"Panel opened");if value == .object {brush.beginAppearanceEdit()};panel=value}
    private var toolbar: some View {
        VStack(spacing:6) {
            if brush.calibrationVisible {CalibrationCard(brush:brush)}
            else if brush.transformEnabled {
                HStack {Text(L10n.text(brush.transformKind.rawValue)).font(.caption);Spacer();Button(L10n.text("取消")) {brush.finishTransformMode()};Button(L10n.text("确认")) {brush.finishTransformMode(confirm:true)}}
            }
            else if brush.modelingPreview != nil {operationCard}
            else if brush.addingAnchor {
                HStack {Text(L10n.text("按住曲线预览，松手添加点")).font(.caption);Spacer();Button(L10n.text("取消")) {brush.stopAddingAnchor()}}
            } else if brush.tool == .select && brush.selectedPath != nil {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:14) {
                        if brush.pathEditing {
                            if brush.editPickMode == .segments,let segment=brush.selectedSegment {
                                Button(L10n.text("此处加点"),systemImage:"plus.circle") {brush.insertPathAnchor(segment:segment.segment,t:segment.t)}
                            }
                            if brush.editPickMode == .points,brush.availablePickModes.contains(.points) {
                                Button(brush.multiSelect || brush.selectedNodes.count>1 ? L10n.text("单选"):L10n.text("多选")) {if brush.multiSelect || brush.selectedNodes.count>1 {brush.useSingleSelection()}else {brush.multiSelect=true}}
                                if !brush.selectedNodes.isEmpty {Button(L10n.text("删除锚点"),role:.destructive) {brush.deleteSelectedPoint()}}
                            }
                        } else {
                            Button(L10n.text("多选对象")) {brush.objectMultiSelect=true;open(.objects)}
                            if brush.loftAvailable {Button(L10n.text("放样")) {brush.beginLoft()}}
                            Button(L10n.text("删除对象"),role:.destructive) {brush.deleteSelectedObjects()}
                        }
                        Button(L10n.text("属性"),systemImage:"slider.horizontal.3") {open(.object)}
                    }.font(.subheadline).padding(.vertical,4)
                }
            }
            if brush.modelingPreview == nil && brush.tool == .pen && !brush.calibrationVisible {
                HStack {
                    Button(L10n.text("添加点"),systemImage:"plus.circle") {brush.addCenterPenPoint()}
                        .accessibilityHint(L10n.text("在中心光标处添加自动平滑锚点；也可双击画布"))
                    if brush.hasDraft {Button(L10n.text("结束路径")) {brush.finishPen()};Button(L10n.text("闭合路径")) {brush.finishPen(close:true)}}
                    Spacer(minLength:0)
                }.font(.caption)
            }
            HStack(spacing:2) {
                Spacer(minLength:0)
                Button(L10n.text("Undo"),systemImage:"arrow.uturn.backward") {brush.undo()}.frame(width:44,height:44).disabled(!brush.canUndo && !brush.isTouching)
                Button(L10n.text("Redo"),systemImage:"arrow.uturn.forward") {brush.redo()}.frame(width:44,height:44).disabled(!brush.canRedo)
                clickMenuButton(.more) {Image(systemName:"ellipsis").frame(width:44,height:44)}
                    .accessibilityLabel(L10n.text("设置与更多"))
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }.padding(.horizontal,8).padding(.vertical,4).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:16))
            .background {ControlTouchShield()}
            .padding(.horizontal,12).padding(.bottom,4)
    }
    private func clickMenuButton<LabelView:View>(_ kind:ClickMenu,@ViewBuilder label:()->LabelView)->some View {
        Button {
            brush.canvasControlTouched();clickMenu=kind
            brush.traceInteraction("MENU open \(kind.rawValue) by click")
        } label: {label()}
        .popover(isPresented:Binding(get:{clickMenu==kind},set:{if !$0 && clickMenu==kind {clickMenu=nil}})) {
            ScrollView(.vertical) {
                VStack(alignment:.leading,spacing:2) {
                    HStack {Spacer();Button {clickMenu=nil} label:{Image(systemName:"xmark").frame(width:44,height:44)}.accessibilityLabel(L10n.text("关闭菜单"))}
                    clickMenuContent(kind)
                }.padding(8)
            }.frame(width:min(290,brush.axisMenuSafeRect.width-12),height:min(kind == .more ? 480:kind == .create ? 220:190,max(80,brush.axisMenuSafeRect.height-24)))
                .buttonStyle(ClickMenuRowStyle()).presentationCompactAdaptation(.popover)
        }
    }
    private func menuAction(_ title:String,_ action:()->Void) {
        clickMenu=nil;brush.traceInteraction("MENU selected \(title)");action()
    }
    @ViewBuilder private func clickMenuContent(_ kind:ClickMenu)->some View {
        switch kind {
        case .create:
            Button(L10n.text("圆 / 椭圆")) {menuAction("ellipse") {brush.beginPresetPreview(kind:.ellipse)}}
            Button(L10n.text("矩形 / 正方形")) {menuAction("rectangle") {brush.beginPresetPreview(kind:.rectangle)}}
            Button(L10n.text("正多边形")) {menuAction("polygon") {brush.beginPresetPreview(kind:.polygon)}}
        case .space:
            ForEach(CoordinateSpace.allCases,id:\.self) {space in
                Button {menuAction(space.rawValue) {brush.transformSpace=space}} label:{HStack {Text(L10n.text(space.rawValue));Spacer();if brush.transformSpace==space {Image(systemName:"checkmark")}}}
            }
        case .extrudeMethod:
            Button {menuAction("region extrusion") {requestExtrusion()}} label:{
                Label(L10n.text("区域挤出"),systemImage:"checkmark")
            }
            Button("Extrude Manifold") {}.disabled(true)
            Text(L10n.text("尚不支持相邻面消解与重叠处理")).font(.caption).foregroundStyle(.secondary)
        case .more:
            Button(L10n.text("视口与显示")) {menuAction("viewport") {open(.viewport)}}
            Button(L10n.text("背景")) {menuAction("background") {open(.background)}}
            Text(L10n.text("语言")).font(.caption).foregroundStyle(.secondary)
            ForEach(AppLanguageChoice.allCases) {choice in
                Button {menuAction(choice.rawValue) {brush.prepareLanguageChange();localization.choice=choice;brush.displayLanguageChanged()}} label:{HStack {Text(choice.displayName);Spacer();if localization.choice==choice {Image(systemName:"checkmark")}}}
            }
            if brush.tool == .pen,brush.hasDraft {Button(L10n.text("取消当前草稿"),role:.destructive) {menuAction("cancel draft") {brush.cancelDraft()}}}
            Button(L10n.text("清除全部…"),role:.destructive) {menuAction("clear confirmation") {brush.cancelDrawing(reason:"Clear menu");confirmClear=true}}
        }
    }
    private var objectRail:some View {
        VStack(spacing:2) {
            if brush.tool == .select,brush.selectedPath != nil,!brush.pathEditing {
                if brush.transformEnabled && brush.transformAxesVisible {
                    railButton("返回操作","chevron.backward") {brush.cancelDrawing(reason:"Return to transform tools");brush.cancelAxisControl();brush.cancelTransformPreview();brush.transformAxis = .free;brush.transformAxesVisible=false}
                    Text(L10n.text(brush.transformKind.rawValue)).font(.caption2)
                    clickMenuButton(.space) {Text(L10n.text(brush.transformSpace == .world ? "世界":brush.transformSpace == .local ? "局部":"视图")).font(.caption2).frame(minWidth:44,minHeight:32)}
                    AxisControls(brush:brush).frame(width:58)
                    if brush.transformKind != .rotate {railButton("数值","slider.horizontal.3") {open(.transform)}}
                } else {
                    railButton("移动","move.3d") {brush.enterTransform(.move)}
                    railButton("旋转","rotate.3d") {brush.enterTransform(.rotate)}
                    railButton("等比缩放","arrow.up.left.and.arrow.down.right") {brush.enterTransform(.scale)}

                }
            }
            if brush.tool == .select,brush.pathEditing {
                componentButton(.points,"点","circle")
                componentButton(.segments,"线","line.diagonal")
                componentButton(.surface,"面","square")
                if brush.canExtrudeSelection {extrudeButton}
            }
            if brush.tool == .brush || brush.tool == .pen {
                railButton("工具参数","slider.horizontal.3") {open(.tool)}
                if brush.tool == .brush {toolButton(.eraser,icon:"eraser")}
            }
            if brush.tool == .select {
                Spacer().frame(height:12)
                modeButton(.object,title:"物体",icon:"cube")
                modeButton(.edit,title:"编辑",icon:"point.topleft.down.to.point.bottomright.curvepath")
            }
            if brush.tool == .select {Spacer().frame(height:12)}
            toolButton(.select,icon:"cursorarrow")
            toolButton(.pen,icon:"pencil.tip")
            toolButton(.brush,icon:"paintbrush.pointed.fill")
            if brush.tool == .eraser {toolButton(.eraser,icon:"eraser")}
            clickMenuButton(.create) {railIcon("创建","plus.circle",selected:false)}
                .disabled(brush.virtualViewActive)

        }.padding(3).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:28))
            .background {ControlTouchShield()}
    }
    private func componentButton(_ mode:PathPickMode,_ title:String,_ icon:String)->some View {
        let reason=brush.pickModeReason(mode)
        let selected=brush.editPickMode==mode && reason==nil
        return Button {brush.setEditPickMode(mode)} label:{railIcon(title,icon,selected:selected)}
            .disabled(reason != nil)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityHint(reason.map {L10n.text($0)} ?? "")
    }
    private func railIcon(_ title:String,_ icon:String,selected:Bool)->some View {
        VStack(spacing:1) {
            Image(systemName:icon).font(.system(size:17)).frame(width:32,height:32)
                .background(selected ? Color.accentColor:Color.secondary.opacity(0.13),in:Circle())
                .foregroundStyle(selected ? Color.white:Color.primary)
            Text(L10n.text(title)).font(.caption2).lineLimit(1).minimumScaleFactor(0.62)
        }.frame(width:52,height:48).contentShape(Rectangle())
    }
    private func toolButton(_ tool:DrawingTool,icon:String)->some View {
        Button {
            if tool == .select {brush.chooseSelectionTool()} else {brush.tool=tool}
        } label:{railIcon(tool.rawValue,icon,selected:brush.tool==tool)}
            .disabled(brush.virtualViewActive && tool != .select)
            .accessibilityAddTraits(brush.tool==tool ? .isSelected:[])
    }
    private func modeButton(_ mode:ObjectInteractionMode,title:String,icon:String)->some View {
        let selected=brush.objectMode==mode
        let disabled=mode == .edit && brush.selectedPath == nil
        return Button {brush.requestObjectMode(mode)} label:{
            VStack(spacing:1) {
                Image(systemName:icon).font(.system(size:17)).frame(width:36,height:36)
                    .background(selected ? Color.accentColor:Color.secondary.opacity(0.15),in:Circle())
                    .foregroundStyle(selected ? Color.white:Color.primary)
                Text(L10n.text(title)).font(.caption2)
            }.frame(width:52,height:52).contentShape(Rectangle())
        }.disabled(disabled).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityHint(disabled ? L10n.text("请先选择对象再进入编辑模式"):"")
    }
    private func railButton(_ title:String,_ icon:String,action:@escaping ()->Void)->some View {
        Button(action:action) {VStack(spacing:1) {Image(systemName:icon).font(.system(size:18)).frame(width:32,height:30).background(.secondary.opacity(0.12),in:Circle());Text(L10n.text(title)).font(.caption2)}.frame(minWidth:52,minHeight:50)}.accessibilityLabel(L10n.text(title))
    }
    private var extrudeButton:some View {
        railIcon("区域挤出","square.3.layers.3d",selected:true)
            .gesture(DragGesture(minimumDistance:0).onEnded {gesture in
                let dx=gesture.translation.width,dy=gesture.translation.height
                if dx < -24,abs(dx)>abs(dy)*1.2 {
                    brush.canvasControlTouched();clickMenu = .extrudeMethod
                } else if hypot(dx,dy)<10 {requestExtrusion()}
            })
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L10n.text("点击挤出，向左滑选择方式"))
            .accessibilityAction {requestExtrusion()}
            .accessibilityAction(named:Text(L10n.text("选择挤出方式"))) {
                brush.canvasControlTouched();clickMenu = .extrudeMethod
            }
            .popover(isPresented:Binding(get:{clickMenu == .extrudeMethod},set:{if !$0,clickMenu == .extrudeMethod {clickMenu=nil}}),arrowEdge:.trailing) {
                ScrollView(.vertical) {
                    VStack(alignment:.leading,spacing:8) {clickMenuContent(.extrudeMethod)}.padding(12)
                }.frame(width:min(240,brush.axisMenuSafeRect.width-16),height:min(168,brush.axisMenuSafeRect.height-16))
                    .buttonStyle(ClickMenuRowStyle()).presentationCompactAdaptation(.popover)
            }
    }
    private func requestExtrusion() {
        guard brush.canExtrudeSelection else {return}
        if brush.needsSweepDirection {
            brush.cancelDrawing(reason:"Choose sweep direction")
            sweepOptions=brush.sweepPreflight()
            open(.sweepDirection)
        } else {brush.beginExtrusion()}
    }
    private var operationCard:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(L10n.text(brush.operationTitle)).font(.subheadline.bold())
                Spacer()
                Button(L10n.text("详细参数")) {open(brush.transformEnabled ? .transform:brush.modelingPreview?.construction != nil ? .construction:.create)}
            }
            if brush.modelingPreview != nil {
                if brush.isExtrusionPreview {
                    HStack {
                        Text(L10n.text("挤出距离 m"));Spacer()
                        TextField(L10n.text("高度"),value:Binding(get:{brush.extrusionValue},set:{brush.updateExtrusion(Float($0))}),format:.number.precision(.fractionLength(0...3)).sign(strategy:.always()))
                            .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation).frame(width:110).accessibilityLabel(L10n.text("挤出高度，米"))
                    }
                    if brush.isSurfaceSweep {
                        Picker(L10n.text("定向挤出方向"),selection:Binding(get:{brush.sweepDirectionChoice},set:{brush.setSweepDirection($0)})) {ForEach(SweepDirection.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}
                        Text(L10n.text("沿单一方向平移副本；不是沿各点法线等厚加厚。确认后为实体。")).font(.caption)
                    }
                    if brush.showExtrudeHelp {
                        HStack {Text(L10n.text("沿黄色箭头拖动高度手柄，确认后生成实体")).font(.caption);Spacer();Button {brush.dismissExtrudeHelp()} label:{Image(systemName:"xmark")}.accessibilityLabel(L10n.text("关闭挤出引导"))}
                    }
                } else if brush.modelingPreview?.construction == nil {
                    Text(L10n.text("拖动画布定位；尺寸和方向在详细参数中调整")).font(.caption)
                } else {Text(L10n.text("检查放样预览；可在详细参数调整对应和封端")).font(.caption)}
            }
            HStack {
                Button(L10n.text("取消"),role:.cancel) {if brush.transformEnabled {brush.finishTransformMode()}else {brush.cancelModeling()}}
                Spacer()
                Button(L10n.text("确认")) {if brush.transformEnabled {brush.finishTransformMode(confirm:true)}else {brush.confirmModeling()}}.buttonStyle(.borderedProminent)
            }
        }
    }
    @ViewBuilder private func panelContent(_ kind:Panel) -> some View {
        switch kind {
        case .sweepDirection:
            Text(L10n.text("选择统一的挤出方向")).font(.caption)
            ForEach(sweepOptions.indices,id:\.self) {index in
                let option=sweepOptions[index]
                VStack(alignment:.leading,spacing:2) {
                    Button {panel=nil;brush.beginExtrusion(direction:option.choice)} label:{
                        Label(L10n.text(option.choice.rawValue),systemImage:option.reason == nil ? "checkmark.circle":"exclamationmark.circle")
                            .frame(minHeight:44)
                    }.disabled(option.reason != nil)
                    if let reason=option.reason {Text(L10n.text(reason)).font(.caption)}
                }
            }
        case .viewport:
            Toggle(L10n.text("白模显示"),isOn:$brush.whiteModel)
            Toggle(L10n.text("显示选中对象的拓扑"),isOn:$brush.showTopology)
            Picker(L10n.text("视点"),selection:Binding(get:{brush.viewpoint},set:{brush.chooseViewpoint($0)})) {ForEach(ViewpointChoice.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}
            if brush.virtualViewActive {
                Picker(L10n.text("投影"),selection:Binding(get:{brush.viewProjection},set:{brush.setViewProjection($0)})) {ForEach(ViewProjection.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
                Text(L10n.text("虚拟视角不使用手机动作输入；可选择、变换、编辑。绘图与创建轮廓请返回 AR。")).font(.caption)
                Button(L10n.text("返回 AR 视角")) {brush.chooseViewpoint(.ar);panel=nil}
            } else {Text(L10n.text("AR 保持真实相机投影；透视和正交切换仅用于虚拟视角。")).font(.caption)}
        case .objects:
            Text(L10n.format("已选 %ld 个对象；两个有效平行轮廓可放样",brush.objectGroupCount)).font(.caption)
            if let reason=brush.loftSelectionReason {Text(L10n.text(reason)).font(.caption).foregroundStyle(.secondary)}
            Toggle(L10n.text("对象多选"),isOn:$brush.objectMultiSelect)
            ForEach(Array(brush.selectableObjects.enumerated()),id:\.element.id) {index,p in
                Button {brush.selectObjectFromList(p.id)} label: {HStack {Text(L10n.format("对象 %ld",index+1));Spacer();if brush.effectiveObjectIDs.contains(p.id) {Image(systemName:"checkmark.circle.fill")}}}
            }
            if brush.loftAvailable {Button(L10n.text("放样")) {brush.beginLoft();panel=nil}}
        case .create:ModelingPanel(brush:brush,mode:.create)
        case .transform:ModelingPanel(brush:brush,mode:.transform)
        case .construction:ModelingPanel(brush:brush,mode:.construction)
        case .background:ModelingPanel(brush:brush,mode:.background)
        case .tool:
            Text(L10n.format("新笔画 / 新路径距离 %.2f m",brush.tool == .pen ? brush.penDistance:brush.tipDistance)).font(.caption.monospacedDigit())
            if brush.tool == .pen {
                Slider(value:Binding(get:{brush.penDistance},set:{brush.setPenDistance($0)}),in:0.10...8,step:0.01).accessibilityLabel(L10n.text("起始距离，米"))
            } else {Slider(value:$brush.tipDistance,in:0.15...4,step:0.01).accessibilityLabel(L10n.text("起始距离，米"))}
            ColorPicker(L10n.text("颜色"),selection:Binding(get:{Color(brush.color)},set:{brush.color=UIColor($0)}),supportsOpacity:false)
            if brush.tool == .brush {
                Text(L10n.format("笔刷粗细 %.0f mm",brush.brushWidthMM)).font(.caption)
                Slider(value:$brush.brushWidthMM,in:2...24,step:1).accessibilityLabel(L10n.text("笔刷粗细"))
                Picker(L10n.text("笔画显示"),selection:$brush.strokeDisplay) {
                    ForEach(BrushStrokeDisplay.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}
                }.pickerStyle(.segmented)
            }
            Text(L10n.text("颜色")).font(.caption)
            HStack {ForEach(colors.indices,id:\.self) {i in
                Button {brush.color=colors[i]} label: {Circle().fill(Color(colors[i])).frame(width:30,height:30).overlay(Circle().stroke(.primary,lineWidth:brush.color == colors[i] ? 2:0))}
                    .accessibilityLabel([L10n.text("粉色"),L10n.text("黄色"),L10n.text("绿色"),L10n.text("青色"),L10n.text("白色")][i])
            }}
            if brush.tool == .pen {
                Toggle(L10n.text("选中点的控制柄"),isOn:$brush.showHandles)
                Toggle(L10n.text("曲面参数线"),isOn:$brush.showSurfaceCurves)
                Text(L10n.text("上下拖动调整中心光标距离；双击落点，第二下按住再拖动调整成对控制柄。")).font(.caption)}
        case .guides:
            Toggle(L10n.text("Snap · 锚点 / 端点 / 闭合"),isOn:$brush.snapEnabled)
            Toggle(L10n.text("显示参考网格"),isOn:$brush.showReferenceGrid)
            Text(L10n.format("参考格不透明度 %ld%%",Int(brush.gridOpacity*100))).font(.caption.monospacedDigit())
            Slider(value:Binding(get:{brush.gridOpacity},set:{brush.setGridOpacity($0)}),in:0...1).accessibilityLabel(L10n.text("参考格不透明度"))
            Text(L10n.text(brush.gridSnapStatus)).font(.caption)
            Picker(L10n.text("显示范围"),selection:Binding(get:{brush.latticeDisplay.extent},set:{brush.setLatticeDisplay(extent:$0)})) {
                ForEach([Float(2),4,8,16,32],id:\.self) {Text(L10n.format("水平 %.0f × %.0f m，高 %.0f m",Double($0),Double($0),Double(min(4,$0)))).tag($0)}
            }
            Text(brush.gridWindowReadout).font(.caption)
            Button(L10n.text("显示范围移到我附近")) {brush.moveGridDisplayNearMe()}.disabled(!brush.showReferenceGrid)
            Text(brush.gridSnapWindowReadout).font(.caption2)
            if brush.gridWindowOutside {Text(L10n.text("你已在显示范围外，可把显示窗口移到附近")).font(.caption).foregroundStyle(.orange)}
            Picker(L10n.text("立体格距"),selection:Binding(get:{brush.latticeDisplay.spacing},set:{brush.setLatticeDisplay(spacing:$0)})) {
                Text(L10n.text("10 cm")).tag(Float(0.1));Text(L10n.text("25 cm")).tag(Float(0.25));Text(L10n.text("50 cm")).tag(Float(0.5));Text(L10n.text("1 m")).tag(Float(1))
            }.pickerStyle(.segmented)
            Text(L10n.format("格架 %.1f × %.1f × %.1f m · %ld 条格线",Double(brush.latticeDisplay.extent),Double(brush.latticeDisplay.extent),Double(brush.latticeDisplay.height),brush.latticeDisplay.logicalLineCount)).font(.caption)
            Text(L10n.text("显示格距不改变 Snap 10 cm；工作室地面格不重复叠加")).font(.caption)
            if let note=brush.latticeNote {Text(L10n.text(note)).font(.caption).foregroundStyle(.orange)}
            if brush.showReferenceGrid {
                Text(brush.gridSpacingReadout).font(.caption2)
                Text(L10n.text(brush.gridPinned ? "网格已 Pin；仅本次会话有效":"参考空间未校准")).font(.caption)
            }
            Toggle(L10n.text("选中点的控制柄"),isOn:$brush.showHandles)
            Toggle(L10n.text("曲面参数线"),isOn:$brush.showSurfaceCurves)
            Toggle(L10n.text("LiDAR 物理遮挡"),isOn:$brush.occlusionEnabled).disabled(!brush.supportsOcclusion || brush.backgroundMode == .studio)
        case .object:
            if let p=brush.selectedPath {
                if brush.pathEditing {
                    ForEach(PathPickMode.allCases,id:\.self) {mode in
                        if let reason=brush.pickModeReason(mode) {
                            Text("\(L10n.text(mode.rawValue)) · \(L10n.text(reason))").font(.caption)
                        }
                    }
                }
                if case .solid(let solid)=p.construction {
                    Text(L10n.text("实体：逻辑面可选；源快照不自动驱动当前几何")).font(.caption)
                    if solid.source != nil {Button(L10n.text("恢复源路径")) {confirmRestoreSource=true}}
                }
                if brush.pathEditing && brush.editPickMode == .surface {Text(L10n.text("曲面选择针对整个 Fill 区域，不编辑内部三角形。")).font(.caption).foregroundStyle(.secondary)}
                if p.preset != nil,brush.pathEditing {Button(L10n.text("转换为自由路径")) {confirmConversion=true;panel=nil}}
                if p.preset != nil {Button(L10n.text("轮廓参数")) {brush.beginPresetPreview(editExisting:true);panel=nil}}
                if case .loft=p.construction {Button(L10n.text("放样参数")) {brush.editLoftParameters();panel=nil}}
                Toggle(L10n.text("Fill"),isOn:Binding(get:{p.fill.enabled},set:{value in brush.changeSelected(L10n.text("Fill 开关")) {$0.fill.enabled=value}}))
                ColorPicker(L10n.text("Fill 颜色"),selection:Binding(get:{swiftColor(p.fill.color)},set:{value in let rgba=components(value);brush.changeSelected(L10n.text("Fill 颜色")) {$0.fill.color=rgba}}),supportsOpacity:false)
                Text(L10n.format("不透明度 %ld%%",Int(p.fill.opacity*100))).font(.caption)
                Slider(value:Binding(get:{Double(p.fill.opacity)},set:{value in brush.changeSelected(L10n.text("Fill 透明度")) {$0.fill.opacity=Float(value)}}),in:0.05...0.9,onEditingChanged:propertyEditing).accessibilityLabel(L10n.text("Fill 透明度"))
                Toggle(L10n.text("Stroke"),isOn:Binding(get:{p.stroke.enabled},set:{value in brush.changeSelected(L10n.text("Stroke 开关")) {$0.stroke.enabled=value}}))
                ColorPicker(L10n.text("Stroke 颜色"),selection:Binding(get:{swiftColor(p.stroke.color)},set:{value in let rgba=components(value);brush.changeSelected(L10n.text("Stroke 颜色")) {$0.stroke.color=rgba}}),supportsOpacity:false)
                Text(L10n.format("Stroke 粗细 %.1f mm",Double(p.stroke.width*1000))).font(.caption)
                Slider(value:Binding(get:{Double(p.stroke.width)},set:{value in brush.changeSelected(L10n.text("Stroke 粗细")) {$0.stroke.width=Float(value)}}),in:0.001...0.03,onEditingChanged:propertyEditing).accessibilityLabel(L10n.text("Stroke 粗细"))
                Text(L10n.text("自动曲线强度")).font(.caption)
                Slider(value:Binding(get:{Double(p.curveStrength)},set:{value in brush.changeSelected(L10n.text("自动曲线强度")) {$0.curveStrength=Float(value);$0.updateAutomaticTangents()}}),in:0...1,onEditingChanged:propertyEditing).accessibilityLabel(L10n.text("自动曲线强度"))
                if brush.pathEditing,let selection=brush.selection,p.nodes.indices.contains(selection.node) {
                    Picker(L10n.text("点类型"),selection:Binding(get:{p.nodes[selection.node].kind},set:{brush.setSelectedKind($0)})) {
                        ForEach(NodeKind.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}
                    }.pickerStyle(.segmented)
                    Picker(L10n.text("编辑部位"),selection:Binding(get:{selection.part},set:{brush.selectPart($0)})) {
                        ForEach(ControlPart.allCases,id:\.self) {Text(L10n.text($0.rawValue)).tag($0)}
                    }.pickerStyle(.segmented)
                    Text(L10n.text(brush.selectionHint)).font(.caption2)
                    if p.preset == nil && p.nodes.count>=2 {
                        Button(L10n.text("当前段中点插入锚点")) {brush.insertPathAnchor(segment:min(selection.node,p.closed ? p.nodes.count-1:p.nodes.count-2),t:0.5)}
                    }
                    if p.closed {Button(L10n.text("平滑闭合接缝")) {brush.smoothClosedSeam()}}
                    Button(L10n.text("删除选中锚点"),role:.destructive) {brush.deleteSelectedPoint()}
                }
                if brush.pathEditing {
                    DisclosureGroup(L10n.text("锚点列表 · 辅助选择")) {
                        Toggle(L10n.text("锚点多选"),isOn:$brush.multiSelect)
                        if brush.selectedNodes.count>1 {Button(L10n.text("切回单选")) {brush.useSingleSelection()}}
                        ForEach(p.nodes.indices,id:\.self) {index in
                            Button {brush.selectAnchorIndex(index)} label: {
                                HStack {Text(L10n.format("锚点 %ld",index+1));Spacer();if brush.selectedNodes.contains(index) {Image(systemName:"checkmark.circle.fill")}}
                            }.accessibilityValue(brush.selectedNodes.contains(index) ? L10n.text("已选择") : L10n.text("未选择"))
                        }
                    }
                }
                if let message=brush.fillFeedback {Text(L10n.text(message)).font(.caption).foregroundStyle(.orange)}
            }
        }
    }
    private func propertyEditing(_ active:Bool) {if active {brush.beginAppearanceEdit()} else {brush.endAppearanceEdit()}}
    private func swiftColor(_ rgba:SIMD4<Float>)->Color {Color(red:Double(rgba.x),green:Double(rgba.y),blue:Double(rgba.z))}
    private func components(_ value:Color)->SIMD4<Float> {
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        UIColor(value).getRed(&r,green:&g,blue:&b,alpha:&a)
        return SIMD4(Float(r),Float(g),Float(b),Float(a))
    }
}

private struct ClickMenuRowStyle:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.frame(maxWidth:.infinity,alignment:.leading).frame(minHeight:44)
            .padding(.horizontal,8).contentShape(Rectangle())
            .background(configuration.isPressed ? Color.accentColor.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:8))
    }
}
