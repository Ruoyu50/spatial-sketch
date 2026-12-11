# ARBrush handoff

## 2026-12-08 参考校准、默认三维格架与持续双光标

- 最终笔刷规则为中心主环固定在 ARView 几何中心，实际青色实点等于当前中心射线位置加屏幕平行微调。旧代码在偏移为零时隐藏实际笔尖，空闲预览始终传零，导致松手后只剩一个环。现在空闲重算当前射线并应用已保留的二维偏移，下一次按下只记录当前偏移及触点。零偏移仍同时识别为白空心环和青色实点；偏移后实点与中心环分离，出画布沿用边缘提示。只有顶部「回中」清零。单击不画，手指越过 6 pt 才起笔，手机不能单独激活。已画笔画保持世界锚定。
- 顶部固定「校准」，随时可用已有参考进入重调。初始直接进入应用，正常追踪后给出未校准的三维参考格。校准在同一面板完成参考高度、参考朝向两步，未要求重新扫描；沿用后台稳定平面观测，也可手动输入高度、沿视线对齐或微调朝向。高度与朝向的实时预览独立于已应用参考，完成后才替换参考和后续 Snap。取消丢弃预览，保留已应用参考、显示范围与显隐。不会改作品坐标或重置 AR 世界原点。「移到附近」仍只移动显示窗口。
- AR 与虚拟视口固定用原有预算内的三维格架，移除立体切换和独立的工作室地面格入口。保留显隐、格距、透明度、显示范围、Snap、LiDAR。旧版形态开关是会话字段，无需写迁移偏好；新代码不从偏好读取二维模式。保留原透明度偏好及其迁移。
- 定向检查通过高度、朝向、草稿不污染已应用参考、默认格架有竖向边且有预算、偏移阈值和接续，另核对了代码默认值、校准提交隔离及回中路径。尚未真实触测，待验证重新校准确认/取消、实际设备旧状态升级后的默认立体格架、HUD 两步操作，以及双光标松手后的分离、观察跟随、下一笔接续和回中。
- 最终签名 Release 增量构建通过（27.04 秒），17:47 EST 在 iPhone 13 Pro Max 原位安装并启动成功。未 Clean、卸载、清除数据或运行 Git/GH。日志 /tmp/arbrush-cal-grid-final.log、/tmp/arbrush-cal-grid-install.log、/tmp/arbrush-cal-grid-launch.log。

## 2026-12-08 笔刷几何中心与拖动激活（松手归中规则已替代）

- 当前笔刷规则，以本节为准。旧版本按下出点、双击复位及跨手势偏移均已移除。偏心证据是上一版中心环和射线共用 usableCanvasCenter：ARView 先扣安全边距，再按从窗口转入本地的 HUD 和工具列矩形缩减画布。笔刷现在把 ARView 自身 bounds 中点同时用作白环位置和相机射线的像素输入。HUD 只参与既有的控件命中与青色边缘提示，其大小不改变笔刷中心。钢笔仍用原定义。
- 合法单指画布起手只记录本地触点和画面状态，进入待定。手指径向位移超过 6 pt 才进入绘图；微调使用超过阈值的径向连续分量。激活首点来自激活时的实际笔尖，没有待定段补线。手机运动不能激活，拖动激活后可只移动手机继续画。每帧中心射线和屏幕微调共用同一世界点做预览和采样，手机运动由射线计入一次。
- 松手时绘制中的笔画正常提交，偏移结束，预览回到几何中心。待定时抬手、取消、切换工具或被多指打断均无样本及历史。绘制中取消或失去追踪沿用已采有效部分提交的规则，无效尾点不会续接。每笔世界锚定、间距过滤、节流、材质和预算沿用。
- BrushTrace 有界记录待定、激活、结束和取消，包含阈值、中心、笔尖与样本数。定向检查通过重复点击与抖动保持待定、阈值附近连续性、激活后固定手指的手机采样、管网格生成、归中计算及代码接线。没有真机触摸验收。待实际核对 HUD 展开及方向切换的居中、连续点按无痕、按住移动手机无痕、激活后手机运动可画、松手归中与独立下一笔，以及钢笔、橡皮、变换操作。
- 签名 Release 增量构建通过（30.81 秒），16:47 EST 原位安装到 iPhone 13 Pro Max。启动请求因设备锁定被 iOS 拒绝。未 Clean、卸载、清除数据或运行 Git/GH。日志 /tmp/arbrush-threshold-build.log、/tmp/arbrush-threshold-install.log、/tmp/arbrush-threshold-launch.log。

## 2026-12-08 笔刷中心主输入与持续屏幕微调（历史，已替代）

- 本节是当前定义，取代下文的固定世界笔尖、只取手机深度、以及起手相机 XYZ 平移叠加版本。现在每帧从同一个 ARFrame 的界面方向视图与投影，计算可用画布中心的射线。沿射线使用当前笔尖距离，作为主光标的世界位置。手机移动及转向都通过该射线表现，无第二次相机位移项。
- 唯一持续的笔尖状态是 UIKit 屏幕点偏移。落笔记下该偏移与触点基准，手指只更新两点之差。按当前视图右／上与中心所在深度的米/点尺度变换，UIKit Y 向下对应负上向。预览与绘图使用同一计算，绘制还保留追踪、距离/有效性校验、过滤及节流。松手不记世界笔尖，改变视角会继续移动指向；已采样笔画仍按世界空间保存。没有增加偏移上限或自动回中。
- 中心用较清晰的白色空心环，偏移用青色笔尖或既有边缘箭头。零偏移时只显示中心环。双击撤回首击的暂留笔画，只清零偏移，笔尖距离和 Undo/Redo 保持。候选第二击如果手指移动或中心世界位置（含转向）跨过既有阈值，立即继续绘图。
- 数学检查通过中心平移及转向、UIKit Y 符号、叠加与偏移接续、清零。另核对了预览/采样共用计算及双击状态接线。仍需真机触摸验证首点、单独移动手机或拖手指、共同移动、松手跟随、双击无残留，以及已画笔画静止。
- 签名 Release 增量构建通过（30.29 秒），16:37 EST 在 iPhone 13 Pro Max 原位安装并启动成功。未 Clean、卸载、清除数据或运行 Git/GH。日志 /tmp/arbrush-center-build.log、/tmp/arbrush-center-install.log、/tmp/arbrush-center-launch.log。

## 2026-12-08 笔刷手机 XYZ 与手指平面叠加（历史，已替代）

- 原因已在代码确认。旧 BrushTipInput 只把手机位移投影到起手前向，因此丢掉横移和竖移。现在笔刷直接使用起手笔尖 +（当前相机世界位置 − 起手相机世界位置）+ 手指映射。手指基底和米/点尺度由起手逆投影冻结，UIKit Y 向下映射为负的屏幕上向。当前相机朝向、额外深度项及逐帧射线均不进入绘图位置计算。钢笔、物体变换及其共用 ScreenDepthInput 规则沿用。
- 绘制时触摸或相机帧都可触发采样；普通起手立即采样首点。候选第二击整段的最大手机三维净移达到 4 mm，或手指超过原阈值，即在该次更新转为绘图。松手仍保留世界笔尖，观察不更新存储坐标。下次触摸重建两套起点。成功双击仍从最新姿态重定位，撤掉首击暂留笔画并保留 Undo/Redo。过滤、节流、材质及资源限制沿用。
- BrushTrace 的 tip updated 记录手机世界 XYZ、手指平面映射的世界 XYZ、结果笔尖及更新前已接收样本数；sample accepted 另记接收后的计数。节流和最近 64 条缓存沿用。路径为 App 容器 Library/Caches/ARBrushDrawingCheck/brush-touch.txt。
- 数学检查分别覆盖 A 手指输入（含旋转后的屏幕基底及 Y 符号）、B 手机三个轴独立输入、C 两者叠加、D 观察后按新位置建立基准时零跳变。E 检查了双击重定位接线和暂留笔画撤回保留 Undo/Redo 的状态逻辑。A–E 的真实触摸均待验收。
- 签名 Release 增量构建通过（30.39 秒），16:09 EST 在 iPhone 13 Pro Max 原位安装并启动成功。未 Clean、卸载、清除数据或执行 Git/GH。日志 /tmp/arbrush-xyz-build.log、/tmp/arbrush-xyz-install.log、/tmp/arbrush-xyz-launch.log。

## 2026-12-08 按住拖动画笔回归排查

- 用户报告双光标版按住拖动不能画。代码证据显示，已经从画布起手的触摸，每次移动和松手还会重新命中测试，划入 HUD 即取消；而笔刷起手有专用状态，移动后仍进入共用的擦除、轴、钢笔、空白选择分支。起笔投影还直接依赖矩阵对角项。这些是可确认的脆弱路径，本轮没有回归当时的真机触摸日志，不能确认哪一项触发了用户这次故障。
- 画布起手仍筛掉工具栏、面板、弹层。合法笔刷单指触摸持续归当前笔画所有，移动直接更新笔尖与采样；HUD 经过不重新分派。相机帧继续处理手机深度。用逆投影得到起手的屏幕轴与尺度。候选第二击一旦超过 8 pt 或 4 mm 深度行程即转为绘图，在同次更新采样，无需等待双击窗口。首点、2 mm 过滤、15 Hz 网格节流、松手提交、世界笔尖、材质和资源限额沿用。
- 针对性 BrushTrace 日志分开记录原生触摸收到或被遮罩拒绝、笔尖拒绝或位移、采样接收或间距拒绝、网格安装/锚定或失败、松手/取消。常态每类每 0.5 秒最多一条，保留最近 64 条于设备 App 容器 Library/Caches/ARBrushDrawingCheck/brush-touch.txt，统一日志也可按 BrushTrace 过滤。文件中没有触摸记录意味着该笔尚未到达画布识别器，需要核对操作和时间。
- 自动几何检查通过冻结屏幕投影、拒绝 2 mm 以下样本、多点生成管网格，以及仅添加一次前向净移。未执行真实触摸验收。安装后第一步只测按住画布拖一笔；若仍失败，读取 BrushTrace 判断停在哪一级。
- 签名 Release 增量构建通过（30.16 秒）。16:04 EST 在 iPhone 13 Pro Max 原位安装并启动成功。未 Clean、卸载、清除 App 数据或执行 Git/GH。日志 /tmp/arbrush-drag-build.log、/tmp/arbrush-drag-install.log、/tmp/arbrush-drag-launch.log。

## 2026-12-08 笔刷双光标与鲜明管面

- 用户反馈鲜明笔画像平线，松手后笔尖回中心。查证笔刷仍使用有厚度的八边管、径向法线和两端封盖，原鲜明材质为 UnlitMaterial。现有 iOS 26.5 部署目标可使用 RealityKit PhysicallyBasedMaterial。鲜明现用原色受光基底、粗糙度 0.65 及 0.45 倍同色自发光补底。立体仍是原受光材质，白模覆盖优先。SceneKit 笔刷也使用受光材质与同级补亮。材质缓存和网格生成节流沿用，没有调整曝光、深度测试或 LiDAR。[Apple 材质文档](https://developer.apple.com/documentation/realitykit/physicallybasedmaterial/emissiveintensity)
- 旧回中心链路是松手 finishStroke 清掉触点、屏幕基准和输入量，refreshPreview 随后在空闲时由中心屏幕射线重算笔尖。笔刷现在另外保存自由笔尖的世界坐标。中心淡色空心环只标记可用画布中心，青色环显示实际笔尖投影，越界显示青色方向箭头。首次有正常且新鲜的追踪时从中心初始化。工具切换及普通 AR 恢复保留现有坐标；追踪不可用时隐藏自由笔尖、保留最后有效点。当前会话没有重置世界原点的路径；新会话初始没有已存笔尖。
- 起手用当前自由笔尖即时采样首点。冻结相机右向、上向、前向和起手投影尺度。XY 只用手指相对拖动，深度只加一次手机前向净位移的世界分量，不沿每帧新相机射线重新计算，也不添加侧移。松手只结束本笔，保留最后世界点；下一笔从该点重新建立输入基准。超出可绘制距离或追踪失效保留最后有效点。
- 复用原画布触摸分发，仅笔刷识别双击。普通首点当下可见；在 280 ms、屏幕拖动 8 pt 与深度行程 4 mm 的判定内，首笔暂缓入历史。第二击若间隔不超过 280 ms、两触点相距不超过 28 pt，先等待它是短击还是继续绘制。双击确认会撤掉暂留首笔并用最新有效姿态和起始距离重定位，不写 Undo 或清空 Redo。若继续拖画，先提交第一笔再从原笔尖开始第二笔。双击追踪不可用时保持世界笔尖。短击识别期间可能短暂看到第一笔的点；普通孤立落笔不等双击窗口。光标是预览资源。
- 自动检查通过管径、侧面法线、封盖（浮点容差）、冻结 XY、横移排除、前向净移、重新落笔基准、暂留笔画提交/撤回以及双语目录。签名 Release 增量构建 27.79 秒。15:59 EST 原位安装到 iPhone 13 Pro Max（4.63 秒），启动成功（0.31 秒）且进程可见。未 Clean、卸载、清除 App 数据或执行 Git/GH。作品仍只在内存，安装和重启不保留上一进程中的作品。
- 未进行真实触摸验收。待验证连续画／松手／侧移观察／再画、越界提示、双击且无残留、快速短画与双击区分、白模来回及现实遮挡下的亮度和管面辨识、橡皮与 Undo/Redo 的真机表现。

## 2026-12-08 点线面、笔刷显示、钢笔 Fill 挤出与白模

- A. 右侧工具列的点／线／面是互斥选择类型。点只命中锚点及控制柄，保留多选与移动；线只命中 Bézier 段，选中后可在原参数处加点；面以几何射线选闭合 Fill 或实体逻辑面。切换清除部件和候选，空白清除部件但保留对象及模式。不可用类型禁用，辅助功能提示与对象属性提供原因。预设可通过属性转换为自由路径。删除锚点和对象沿用各自入口；线段删除与拆分/Fill 的含义待定。
- A. 复用右侧工具列及底部操作区。钢笔保留落点、结束、闭合、取消草稿和曲线设置，笔刷参数含颜色、宽度、显示，橡皮入口只用于笔刷。对象选择继续提供移动、旋转、缩放。沿用工具设置点开后操作的面板，公共视口和背景设置仍在「更多」。
- B. 亮度证据是上一版所有常规画笔使用受光 SimpleMaterial，颜色会被光照与管面法线调制。默认鲜明使用深度正常的无光照材质，立体继续使用法线与受光材质。保留快捷色板及新增自选色；颜色和 2–24 mm 宽度用于新笔画。已画笔画保留独立颜色/半径，橡皮、Undo/Redo 与虚拟视图按保存的宽度处理。显示切换只替换材质，缓存有上限，没有改曝光、全局灯光、深度/LiDAR 设置或文档历史，不支持事后改色。
- C. 代码走查发现两个流程错位。原点/线/面共用命中优先级，线命中可抢走 Fill；旧 Fill 渲染还能为开放路径生成看似可用的填充，而挤出又要求闭合。另有近似平面分类让某些钢笔路径绕过方向面板，直接使用平面盖。现在只从编辑的面类型及实际选中的闭合 Fill 开始。钢笔 Fill 一律从真实显示网格预检参考法向和世界轴，各方向独立给出原因；通过的方向可生成预览。平面预设继续用现有法向快捷路径。已有区域挤出、预算、失败保留上一有效预览、取消/确认、Undo 与源快照不变。部分曲面在所有方向仍会因折叠、退化、自交或预算被拒绝。
- D. 在同一 AR 和 SceneKit 视口上做白模材质覆盖。统一灰白并沿用已有白模/工作室灯光；有面的对象隐藏装饰描边、AR 参数线，开放路径仍显示为线。拓扑独立开关默认关闭，仅绘制选中对象预算内的线。保留选择高亮，关闭白模恢复原样式。切换不改文档。尚缺虚拟视图自由环绕、平移和缩放，本轮未扩展导航、双指/手机法线挤出或 Extrude Manifold。
- 验证覆盖模式分发路径、空白状态保护、组件能力、笔宽对应的橡皮命中、双语目录、封闭曲面源形状/平移副本、坏方向拒绝与连续实体区域挤出。显示覆盖和挤出选择器接线做了代码检查；这些证据不代表真实触摸验收。待用户检查类型互斥与按钮大小、鲜明/立体颜色与实际遮挡、白模及拓扑的恢复、钢笔 Fill 换方向、取消、确认与 Undo。
- 15:04 EST 最终签名 Release 构建成功（42.28 秒），复用 Xcode 现有 DerivedData。iPhone 13 Pro Max 原位安装（1.36 秒）及启动（0.26 秒）成功。未 Clean、卸载、清除 App 数据或运行 Git/GH。日志 /tmp/ARBrush-dec8-final.log、/tmp/ARBrush-dec8-install.log、/tmp/ARBrush-dec8-launch.log。

## 2026-12-01 手机平移旋转、直接部件选择与连续区域挤出

- 阶段 A 保留「手指／手机」切换与既有单指、双指和 XYZ。手机模式用起手位置和冻结的相机右/上向量，把当前 AR 世界位移投影成横向和纵向输入。集中倍率为 15°/cm，0.35 mm 径向软死区。无时域延迟，缓慢累计位移也可越过死区。相机朝向变化与前后位移不进入计算。每次从起手姿态绕物体中心计算，松手停止。继续沿用单选 AR、追踪和历史规则。
- 编辑的点击顺序是直接命中的点/柄、线段、Fill 或逻辑面、空白。点和柄在有效命中中比较屏幕距离，近似重合时比较深度；实体和预设不暴露伪锚点。空白清除部件并保留对象。现有显式多选和空白修饰手势保留；Fill 点击不启动多选修饰手势。
- 选择、钢笔、画笔、橡皮和「创建」移入同一个可滚动右侧工具列。物体/编辑独立分组，变换按上下文出现，底部保留 Undo/Redo、设置和当前操作。创建与方法弹层可在松手后点击。物体位置锁定入口、长按手势、锁图标及变换限制已停用；兼容字段仍保留。参考网格校准及网格 Pin 沿用。
- 用户反馈二次挤出像没有保留前一次。修改前的定向测试复现了盒子面操作始终只有 6 个面、8 个顶点。物体模式还会把已挤出对象重新送入原高度预览。区域挤出现在从编辑中选中的有效 Fill 或逻辑面开始，单选线段和物体模式均不提供入口。已确认的实体使用新增区域流程，高度调整仅影响当前未确认预览。
- 初次 Fill 挤出沿用原封边和曲面安全验证，平面 Fill 沿轮廓法向。非平面 Fill 在预览前检查参考法向和世界 X/Y/Z。逐方向显示可用性及拒绝原因，参考法向失败不阻止选择其他可用方向。方向、距离或预算检查失败时保留上次有效预览。
- 实体区域挤出当前支持一个平面逻辑面，朝外距离 1 mm–4 m。移除旧连接面，沿原共享边界焊接新侧壁，保留其他面和旧段，新端面自动选中。用支撑平面确认旧实体位于挤出方向的另一侧。向内、非平面端面及无法证实不重叠的面拒绝。每次确认独立入历史，取消保留原几何和原选面，Undo/Redo 按既有策略恢复几何并清理陈旧部件选择。顶点、三角形、面、描边和场景预算均适用。
- 圆形挤出按钮默认启动「区域挤出」，左滑后显示可点选的纵向列表。Extrude Manifold 入口禁用。Blender 的该操作会在向内挤出时拆分并消解相邻面。当前实现没有可靠的相邻面消解或重叠处理；本轮不加入第三方依赖、边挤出、双指或手机法线挤出。非平面 Fill 的定向挤出仍限于现有安全条件。[Blender 4.3 手册](https://docs.blender.org/manual/en/4.3/modeling/meshes/tools/extrude_manifold.html)
- 阶段 A 签名增量构建通过（29.11 秒），随后完成 B/C。定向检查通过手机平移、深度排除、小位移和起手重置、点/柄与线段命中、连续盒体和侧面挤出、相邻重叠与预算拒绝、原曲面扫掠及坏方向拒绝。控制器替身核对了取消不入历史、确认选新端面和两次确认的独立 Undo 快照；双语和模式状态检查通过。
- 最终签名 Release 构建复用 /tmp/ARBrushBuild（27.92 秒）。21:15 EST 在已配对 iPhone 13 Pro Max 原位安装（2.09 秒）并启动（0.19 秒）。日志位于 /tmp/ARBrush-extrude-final.log、/tmp/ARBrush-extrude-install.log、/tmp/ARBrush-extrude-launch.log。未 Clean、卸载、清除 App 数据或执行 Git/GH。
- 本轮没有真实触摸验收。待实测手机只转不移的 AR 抖动、慢移和松手重置，点/线/Fill 可达性，小屏工具列及弹层，矩形两次挤出加侧面、逐次 Undo、取消和方向失败后重选。

## 2026-12-01 自由旋转、坐标系和模式按钮

- 旋转工具现在只有一个自由输入方式按钮，显示「手指」或「手机」并换图标和颜色。切换仅改变输入方式、取消未提交预览并清除按钮选轴，切换不写历史。左侧或画布无额外自由旋转控件。
- 画布分发优先级为 UI 及弹层、命中的三维轴/环、自由旋转，最后才是既有画布工具。手指旋转在其范围内捕获第二指并隔离编辑多选。单指拖动横向绕冻结的视图 Y、纵向绕视图 X，双指夹角的变化绕视线滚转。单指到双指或任一指先离开时重设采样基准，保留已应用的四元数；下一次手势从上次提交姿态继续。起手没有中心或外围分区。画布环只用自身命中轴，右侧选轴不变。
- 手机旋转仅限 AR 物体模式下单选。按住未被控件或轴环占用的画布，快照物体和 AR 相机朝向。每次预览使用当前相机四元数乘起手四元数的逆，作用在起手物体姿态和操作中心上。忽略手机平移及屏幕拖动，Pin 保持固定中心。激活时按钮变绿、顶部显示提示，松手固定。取消、失活、追踪不足或姿态过期恢复起手文档并停止。每次有变化的自由手势提交一个变换步骤，空手势无历史。操作内 Undo/Redo 可用，确认后各步骤进入全局历史。
- 右侧 X/Y/Z 的纵向拖动使用相对量。左滑锁定后打开可在松手后点选的纵向常用角度；静止 520 ms 长按打开锚定该轴的输入弹层。离开 5 pt 静止范围后取消长按，纵向拖动和左滑方向锁定互斥。输入弹层支持确认、取消及 ±180°，与常用角度均为世界绝对角度。独立旋转精确入口移除。多选显示混合姿态，绝对输入仅单选。移动和缩放保留自己的数值入口。
- 世界轴采用参考格 yaw，Y 向上，未校准时以当前 AR 世界轴为基准。局部轴从主选物体的姿态框架取得，视图轴在约束手势开始时冻结相机方向；自由手指旋转始终基于冻结视图。切换或重新定向参考系只改变解释坐标，不改作品或 AR 世界原点。
- 姿态读数和绝对输入统一使用校准世界基。对象旋转矩阵相对世界基分解为固定轴 X、Y、Z 顺序，列向量形式 R = Rz(z) · Ry(y) · Rx(x)。角度范围为 [-180°, 180°]；初始标准解 Y 在 [-90°, 90°]，随后选择靠近前一读数的等价分支，奇异位姿尽量沿用前一 X 并解算 Z。±180° 边界可回绕。输入一轴时保持当前分支的另外两分量，重建完整目标四元数；局部和视图约束拖动与此世界分解是不同操作。读数来自实际姿态框架而非手势增量。
- 「物体」「编辑」只在选择工具的右侧列出现，位于变换控件下方，有间距、52 pt 触控和互斥高亮。底部入口删除。未选中有效对象时禁用「编辑」并提示先选择。无修改退出复用原模式流，保留主选、文档与 Undo/Redo。
- 待定项为手机辅助移动/完整抓取、单指/双指曲面挤出、多选绝对角度和编辑部件的手机旋转。本轮没有实施。
- 定向检查通过四元数横纵旋转、双指滚转及换指接续、手机相对姿态和固定中心、欧拉分支与奇异点往返、取消/空手势/单历史步、轴方向互斥、模式状态和双语目录。复用 /tmp/ARBrushBuild 完成签名 Release 构建 26.45 秒，20:47 EST 原位安装 iPhone 13 Pro Max（1.71 秒），启动成功（0.19 秒）。日志位于 /tmp/ARBrush-rotation-delivery-build.log、/tmp/ARBrush-rotation-install.log、/tmp/ARBrush-rotation-launch.log。未 Clean、卸载、清除 App 数据或执行 Git/GH。
- 本轮没有真实触摸验收。待实测手指连拖、加减指、手机按下/平移/松手再次按下、跟踪中断回退、视图轴冻结、XYZ 与画布环独立、弹层松手可点和键盘避让、绝对角度撤销以及物体/编辑互斥和小屏布局。

## 2026-12-01 模式入口、旋转与整笔橡皮

- 退出编辑后出现重复入口的代码原因是物体状态重新显示底部操作区和右侧操作栏的「编辑模式」，同时独立模式栏也有编辑按钮。现在底部主工具行只有一个随状态切换的「编辑模式 / 完成编辑」按钮，重按 Select 仍可退出。减少一整行模式控件并收紧底栏，保留选中对象编辑时的部件按钮和右侧操作。无修改退出的状态检查确认文档、主选物体及 Undo/Redo 栈不变。
- 旋转模式中，画布使用以物体或选组中心为投影圆心的虚拟轨迹球。圆内起手可自由翻转，外围起手沿圆周拖动可滚转。AR 手势冻结起手时与界面方向匹配的相机基，虚拟视角使用对应虚拟相机基。直接拖画布上的轴或环时临时使用命中的轴，右侧 X/Y/Z 按钮选择保持独立。右侧轴上下拖动及旋转时左滑纵向常用角度列表沿用现有入口。
- 展开「工具」后可选橡皮。AR 追踪正常时，点击画布在画笔的已完成点迹和中心线管段中选择最近的命中，一次删除一整笔。空击或拖离不会产生历史。擦除只访问画笔集合，钢笔路径与实体不受修改。拾取使用 6 mm 世界空间半径近似笔画，遮挡由渲染处理，橡皮拾取未查询 LiDAR 或其他对象的遮挡。删除释放网格、分离实体和锚点并回收点数。Undo 按原顺序恢复笔画，Redo 再擦除。保留 128 笔/对象合计、20,000 点合计、每笔 1,024 点和 64 个全局历史项上限。
- 原画笔管状网格已有径向法线，AR 画笔默认无光照，白模已用受光材质；虚拟视口原来对普通彩色管线使用恒定光照。画笔现在复用原网格法线，AR 使用粗糙非金属材质，虚拟视角复用现有灯光。笔画颜色、世界坐标和既有遮挡设置保持。没有按距离淡出，也没有新增逐帧网格生成。
- 基线已实现画笔、Bezier 钢笔、曲面 Fill、对象和部件选择、对象变换、参考格与吸附、兼容设备的 LiDAR 遮挡、中英本地化、预设及受限挤出/放样、白模和虚拟视点。用户此前认可的是现有曲面 Fill 效果，退出后重复入口是故障反馈。本轮模式退出、UI 布局、轨迹球与轴按钮手感、橡皮命中和立体明暗均未经过用户真机触摸验收。
- 先通过模式入口接线和轨迹球翻转、外围滚转及零位移检查，并完成该阶段 Release 构建，再实现橡皮和笔画材质。最终通过模式状态替身、笔画点/管段最近命中、擦除 Undo/Redo 及资源/计数替身、选择和双语目录检查。签名 Release 构建复用 /tmp/ARBrushBuild，最终耗时 26.87 秒。20:02 EST 在 iPhone 13 Pro Max 原位安装并启动成功，进程可见。安装 5.38 秒，启动 0.26 秒。未 Clean、卸载、清除 App 数据或执行 Git/GH 命令。最终日志前缀 /tmp/ARBrush-interaction-，文件为 final-build.log、install.log、launch.log。

### 曲面定向挤出分析

- 当前从单个闭合、Fill 开启且有有效网格的非平面曲面进入。网格必须是单边界、连通、无洞的圆盘。挤出方向上的投影要求三角形同向且不退化、边界简单且不自交。实现复制并沿同一方向平移整个曲面，再封边。距离允许正负 1 mm 到 4 m。
- 折叠、与方向近切、边界坍缩或自交，网格夹点、不连通或有洞，以及接近零距离、退化体积、顶点/面/三角形或描边预算超限都可能失败。方向或距离更新失败时保留最后有效预览。首次固定用平均参考法向及 0.2 m 尝试，若失败就没有预览面板，因而无法在现有流程里继续试 X/Y/Z。
- 可以先把方向选择移到预览生成前，预检参考法向和世界轴并显示各方向失败原因，继续使用目前的投影验证、几何预算和源 Fill。另可在正式生成网格前回报细分后的预算估计。本轮仅分析，单指/双指挤出及手机法线手势均未实施。

## 2026-12-01 模式切换收尾

- 继续使用既有的物体、编辑和完成编辑按钮，重按 Select 也能返回物体模式。无修改切换保留当前物体，文档及 Undo/Redo 栈保持原状态。本轮在切换时把对象多选收拢为当前物体。
- Undo/Redo 恢复路径文档后，清除旧部件选择和候选，过滤已经不可选的对象。若主选对象消失，从剩余选中对象恢复主选，若无主选则退回物体模式。若当前编辑选择类型已不可用且存在可用类型，则切换到可用类型。
- 本轮应用源码仅涉及 Brush.swift 中的切换与选择恢复。对象架构、实体面挤出、自由曲面挤出及多视角内容属于下方 11 月 17 日基线。本轮这些功能未施工；此前 B、C、D 项继续挂起。
- 定向检查从 Brush.swift 取出两个状态方法，以替身隔离设备和渲染依赖，覆盖无修改退出、对象多选收拢、Undo/Redo 栈不变、恢复文档后清掉旧部件、主选失效时退出。Release 签名构建通过。复用 /tmp/ARBrushBuild，未 Clean、未卸载、未清除 App 数据。没有提交、推送或改动 Git 历史。
- 19:35 EST 已在 iPhone 13 Pro Max 上原位安装。启动被 iOS 以签名、权限或描述文件信任相关的 Security 错误拒绝。主机端签名校验通过，App 和团队标识与描述文件一致，且描述文件包含该 iPhone。手机侧具体原因尚未确认。待启动后用真实触屏验收完成编辑、物体按钮和重按 Select，并检查选择保留及实际 Undo/Redo。
- 本轮完整代码修改用时未知，写入脚本耗时 0.002 秒。定向测试编译 0.73 秒，执行 0.18 秒。Xcode 成功构建 33.97 秒。安装 5.24 秒，启动尝试 0.19 秒。失败尝试分别为首次编译测试替身 1.96 秒、首次 Xcode 签名检查 4.09 秒，失败启动已计入安装启动一项。单独等待和排查耗时未知。日志路径前缀为 /tmp/ARBrush-mode-，文件为 test.log、build.log、signing.log、install.log、launch.log。

## 2026-11-17 基线

Updated 2026-11-17: explicit object/edit modes, free transforms and direct gizmos, canonical solid faces, restricted directional surface sweep, independent viewport/display.
Previous evidence: [fill/grid handoff](Documentation/HANDOFF-fill-grid-2026-11-17.md). Read this file, README and actual code before continuing.

## Evidence and protected baseline

User reports the existing surface effect is very good. Preserve it. Latest user faults: unchanged Edit Path could not exit, hidden Fill entry, inherited axis constraints, incompatible component operations, no box faces and nonplanar sweep still deferred. These are fault reports, not acceptance of this implementation.

No git/gh, project recreation, Clean, uninstall, data erase, new dependency, publishing, RoomPlan, hardware, sculpting or full topology editor. Existing project and stable /tmp/ARBrushBuild used. Work remains memory-only; restart/install warnings were given. No save claim.

SmoothSurface.swift, FillGeometry.swift and SpatialInput.swift algorithms unchanged. SHA256 respectively 87eedc6ffd2ec52fa943682d3bb6c0189ebb780c852107548485d851989f742a, 7d5baeadd7cd4dd73cefaed455d49639dd67ef8e5761b621dd9bcdf99b7b7b87, b1079fe200ad25b90d0f39bf196bf36abed33485a5ff8ab84c0b191100fab0ef.

## 1. Explicit mode and exit repair

ObjectInteractionMode is independent of Select. Visible Object/Edit controls and the retained Done Editing button invoke switchObjectMode/finishEditing directly; Select re-tap invokes chooseSelectionTool rather than assigning an unchanged tool value. Code inspection confirmed same-tool assignment could bypass tool-change cleanup. Available prior input logs did not capture the reported Done Editing failure: do not claim its unique device cause was proved.

Mode changes cancel unfinished gestures and modeling previews, retain completed preview transforms and confirmed content, clear component/multiselect/candidate/highlight state and keep a valid object selection. Changing level precedes cleanup renders. No edit is required to exit; no empty history push. MODE request/applied logs include trigger, documentUnchanged and historyDelta. Buttons have >=44-point hit height. Deletion/history/tool/lifecycle cleanup uses the same component validity rules. Physical button and interruption acceptance pending.

## 2. Default free and direct transform controls

Every new Move/Rotate operation resets to Free; uniform positive Scale remains default. Kind/object changes cannot silently inherit XYZ. Free movement keeps the existing screen/depth model; free rotation is view-relative. XYZ controls remain vertical, immediate up/down drag and left-swipe vertical signed-angle list. Exact angle input requires an explicit axis, never silently X.

GizmoInteraction generates shared screen hit/display arrows and rotation rings. Moves use the frozen screen-axis scale; rings use closest projected ring parameter with angular unwrapping. Near camera-facing arrows/edge-on rings are omitted and right-side buttons remain available. One gesture is one pending history step; cancel restores that step, operation Cancel restores operation baseline. Pin still blocks translation while allowing rotation/scale around the fixed center. Real manipulation not yet accepted.

## 3. Unified components without flattening source data

Same BezierPath object ID, selection, styles, transform and history envelope now supports Construction.solid(SolidDefinition). ObjectComponentAccess advertises real capabilities: curves expose points/segments/Fill; canonical solids and planar extrusions expose logical faces. Loft remains parameter-editable; no invented mesh component mode.

SolidDefinition vertices/faces are authoritative welded canonical geometry. SolidProfile is an immutable source snapshot for explicit reversible Restore Source, not a second live geometry driver. Preset/source nodes retained for compatibility are not editable solid components. Parameter extrusion converts explicitly before direct face edits, and conversion is undoable. Direct edits clear sweep driver metadata; source restoration does not promise arbitrary edited topology can be driven by old parameters. Appearance transactions are ended before conversion/restoration to avoid duplicate history.

## 4. Logical solid faces and limited face extrusion

SolidTopology generates stable base/end/side IDs, canonical triangle indices and shared boundary vertices. A rectangle extrusion has exactly six logical quad faces; each pair of triangles and display backfaces belongs to one face. Nearest positive ray hit selects the frontmost logical face. One reusable highlight resource preserves stored materials. Blank selection, deletion and Undo repair stale face IDs.

Face extrusion currently supports rectangular boxes only. It translates the selected face's shared vertices along its outward normal and updates adjoining boundaries, preserving six faces without internal caps/cracks. Negative distances are allowed only while valid positive volume remains. Convexity, degeneration and bounds reject invalid previews; last valid preview is retained. It is not arbitrary polygon-face topology extrusion. Other solids retain face selection and whole-object transforms, but unsupported face operations explain the box limitation.

## 5. Restricted nonplanar Fill directional sweep — implemented

Closed visible valid Fill only, single simple boundary/disk, no holes. Existing source Fill construction is unchanged. SolidTopology.boundary extracts the actual refined canonical mesh ring using edge adjacency, validates disk Euler/connectivity and vertex links, and rejects double-sided display input. It does not assume original boundaryCount remains the refined ring length.

Direction choices include source normal and world axes. The conservative safety certificate requires nonfolding projected triangles with consistent orientation and a simple noncollapsed projected boundary. This restricts the source to a graph in the chosen direction; it is not a general 3D intersection solver. Valid graph translation yields two preserved curved caps plus side walls using the refined ring. Canonical vertices are welded; render vertices split by face for appropriate normals. Closed edge pairing, positive volume, degeneracy and budgets are checked. Unsafe/tangent directions and zero distance reject with reason and retain last valid preview. This is a single-direction sweep, not equal normal thickness or arbitrary surface solidification.

Confirm retains the same ID/styles and canonical solid with passive source snapshot; Restore Source or Undo reverses conversion. Surface confirmation logs actual vertex/face counts and source retention. No Manifold dependency was required or added.

## 6. Independent viewport, projection and display

White Model is an independent temporary material override with lighting; stored Fill/Stroke colors stay unchanged. Brush and object displays use the override consistently. Turning it off restores their appearance.

ModelViewportCamera is pure world-space camera math. A bounded isolated SceneKit view mirrors document/preview geometry for Model/Front/Side/Top, with independent perspective/orthographic projection; AR keeps its real camera projection. Mirror resources are released on AR return and rendering is capped at30fps. Active projection, ray picking, component depth, gizmo and edits use the chosen viewport, not ARCamera in virtual mode. Virtual editing uses screen controls only: phone movement supplies no virtual depth; Brush/Pen/profile creation require AR. No new orbit gesture was added. Changing camera does not change document transforms/session/world origin.

SceneKit projection uses SDK-documented projectionTransform/projectPoint conventions; entry/projection changes log native-versus-adapter screen error. Actual device rendering/hit agreement is still pending; pure projection tests alone do not prove it. SceneKit is isolated to this view, no third-party renderer dependency.

## 7. Budgets, localization and regression protection

Canonical/render solid caps4096 vertices,6144 triangles,512 logical faces. Tube mesh budgets retained; solid outline estimate obeys8194 vertices. Highlight is one reusable bounded resource (8192 vertices/12288 triangles). Curved side strips do not all become decorative seam tubes; only real corner seams/cap outlines are shown. Existing document point/history/curve/Fill caps and final-update throttling retained. Preview geometry is cached rather than revalidated every idle frame. No per-point entities or unlimited subdivision. Existing grid calibration/Pin/Snap/LiDAR/background/depth protections remain.

Localizable.xcstrings has483 en/zh-Hans entries compiled into the final bundle; new modes/statuses/controls use the same localization. Layout and native gestures in both languages and large type still need physical checks.

## 8. Checks and deployment evidence

SolidChecks passed: six box faces and nearest face hit, every box face extension, positive/negative planar baseline, inversion rejection, source retention/transforms, curved automatic Bezier Fill sweep and refined ring, invalid tangent direction, zero distance and double-sided input rejection. Curved source1089 vertices/1920 triangles from32 original boundary samples; refined ring is larger and tested. Model/front/side/top × perspective/orthographic × portrait/landscape project/ray checks, orthographic parallel rays and gizmo start-zero/unwrap also passed. A fixture's exact floating screen-center equality was corrected to0.01-point tolerance; that was a test assertion failure, not user acceptance.

Existing ModelingChecks passed concave +/- extrusion, presets, group transforms, positive scale guard, supported circle and triangle/hex loft, unsupported-pair rejection and exact path insertion. Logs: /tmp/ARBrush-solid-final-tests.log and /tmp/ARBrush-solid-modeling-results.log. These are mathematical/code checks, never real touches.

Final existing-project Release build succeeded (/tmp/ARBrush-solid-final-interaction.log),31.251s. No Clean. Signature/catalog and source/build manifest checked before final install; manifest /tmp/ARBrushBuild/verified-solid-view-2026-11-17.json. Final in-place install succeeded2026-11-17 21:59:57 in1.619s to paired iPhone13 Pro Max, bundle com.ruoyu50.ARBrush, without uninstall/data erase.

Final process launched22:01:57 in0.297s; first normal AR pose2.331s after Brush init; cursor usable pose restored in actual device console. /tmp/ARBrush-solid-console.log records real input diagnostics; attached host session97720 (may end between turns). /tmp/ARBrush-solid-view-timings.json records timings. No synthetic device drawing was used. Startup/valid pose proves launch only, not modeling acceptance.

## 9. Pending user test groups — ask A first

A. Skip/calibrate if needed; create/confirm rectangle, select it, Edit, change nothing, Done Editing/Object. Reenter then tap Select. Object and position remain; no empty Undo. Check MODE logs.
B. Rectangle→Extrude→confirm→Edit/Faces→select front/side/bottom→face Extrude→conversion confirmation→height→confirm→Undo. Check whole-face highlight/nearest hit, pin rotation and cancellation.
C. Closed gently curved Bezier Fill→directional sweep→safe direction/distance→confirm→select result→free transform. Also try rejected tangent direction and verify last valid preview/source preserved.
D. Material/White toggle; virtual model/front/top perspective and ortho, select faces/use handles, returnAR. Verify colors/world positions/selection/rays and logs; lock/unlock and cancel regression.

No A/B/C/D real user acceptance received yet. Do not report feel, six-face usability, free sweep interaction or virtual correctness as passed. Preserve all previous pending menu/rotation/grid/recovery acceptance until explicitly tested. No sculpting, arbitrary mesh vertex/edge editing, RoomPlan, sharing or hardware added. Future topology work needs a separate design.
