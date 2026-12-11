import Foundation
import simd

enum DrawingTool: String, CaseIterable { case brush = "画笔", eraser = "橡皮", pen = "钢笔", select = "选择" }
enum ControlPart: String, CaseIterable { case anchor = "锚点", incoming = "入柄", outgoing = "出柄" }
struct PathSelection: Equatable { var pathID: UUID; var node: Int; var part: ControlPart }
enum NodeKind: String, CaseIterable { case corner = "角点", automatic = "自动平滑", manual = "手动平滑" }
struct FillStyle: Equatable { var enabled = true; var color: SIMD4<Float>; var opacity: Float = 0.30 }
struct StrokeStyle: Equatable { var enabled = true; var color: SIMD4<Float>; var width: Float = 0.008 }
struct BezierNode: Equatable {
    var position: SIMD3<Float>
    var incoming: SIMD3<Float>
    var outgoing: SIMD3<Float>
    var kind: NodeKind = .automatic
    var smooth: Bool {
        get { kind != .corner }
        set { kind = newValue ? .manual : .corner }
    }
    var incomingEdited = false
    var outgoingEdited = false
    init(_ p: SIMD3<Float>) { position = p; incoming = p; outgoing = p }
}
struct BezierPath: Equatable, Identifiable {
    let id: UUID
    var nodes: [BezierNode] = []
    var closed = false
    var finished = false
    var fill: FillStyle
    var stroke: StrokeStyle
    var curveStrength: Float = 0.65
    var preset:PresetDefinition?
    var construction:Construction?
    var localBasis:simd_float3x3?
    var positionPin:SIMD3<Float>? // Session-only world pivot; rotation/scale do not transform it.
    var color: SIMD4<Float> { stroke.color }
    init(color: SIMD4<Float>) { id = UUID(); fill = FillStyle(color: color); stroke = StrokeStyle(color: color) }
    mutating func rebuildPreset() {if let preset {nodes=preset.nodes();closed=true;finished=true}}
    mutating func insertAnchor(segment:Int,t:Float)->Bool {
        let segments=closed ? nodes.count:nodes.count-1
        guard preset==nil,construction.map({if case .extrusion = $0 {return true};return false}) ?? true,
              segment>=0,segment<segments,nodes.count<64,t>0,t<1 else {return false}
        let next=(segment+1)%nodes.count,a=nodes[segment],b=nodes[next]
        func mix(_ a:SIMD3<Float>,_ b:SIMD3<Float>)->SIMD3<Float> {a*(1-t)+b*t}
        let q0=mix(a.position,a.outgoing),q1=mix(a.outgoing,b.incoming),q2=mix(b.incoming,b.position),r0=mix(q0,q1),r1=mix(q1,q2),p=mix(r0,r1)
        nodes[segment].outgoing=q0;nodes[segment].outgoingEdited=true;nodes[segment].kind = .manual
        nodes[next].incoming=q2;nodes[next].incomingEdited=true;nodes[next].kind = .manual
        var inserted=BezierNode(p);inserted.incoming=r0;inserted.outgoing=r1;inserted.kind = .manual;inserted.incomingEdited=true;inserted.outgoingEdited=true
        nodes.insert(inserted,at:segment+1)
        return true
    }
    mutating func append(_ point: SIMD3<Float>) -> Bool {
        guard !finished, !closed, nodes.count < 64, point.isFiniteVector else { return false }
        if let last = nodes.last {
            guard simd_distance(last.position, point) >= 0.001 else { return false }
            let delta = (point - last.position) / 3
            // Defaults are straight, with separately editable noncollapsed handles.
            if !last.smooth && !last.outgoingEdited { nodes[nodes.count - 1].outgoing = last.position + delta }
            var node = BezierNode(point); node.incoming = point - delta
            nodes.append(node)
        } else { nodes.append(BezierNode(point)) }
        updateAutomaticTangents()
        return true
    }
    mutating func updateAutomaticTangents() {
        guard nodes.count > 1 else { return }
        for i in nodes.indices where nodes[i].kind == .automatic {
            let center = nodes[i].position
            let previous = i>0 ? nodes[i-1].position : (closed ? nodes.last!.position : nil)
            let next = i+1<nodes.count ? nodes[i+1].position : (closed ? nodes[0].position : nil)
            let a = previous.map { center-$0 }, b = next.map { $0-center }
            let la = a.map(simd_length) ?? 0, lb = b.map(simd_length) ?? 0
            var direction = SIMD3<Float>.zero
            if let a,let b,la>0.0001,lb>0.0001 { direction = a/la+b/lb }
            else if let a,la>0.0001 {direction=a/la}
            else if let b,lb>0.0001 {direction=b/lb}
            if simd_length_squared(direction)<0.01 { nodes[i].incoming=center;nodes[i].outgoing=center;continue }
            direction=simd_normalize(direction)
            let span = previous != nil && next != nil ? min(la,lb) : max(la,lb)
            let length = span/3 * min(1,max(0,curveStrength))
            if !nodes[i].incomingEdited {nodes[i].incoming=center-direction*length}
            if !nodes[i].outgoingEdited {nodes[i].outgoing=center+direction*length}
        }
    }
    mutating func setKind(_ kind: NodeKind, at indices: Set<Int>) {
        for i in indices where nodes.indices.contains(i) {
            nodes[i].kind=kind
            if kind != .manual {nodes[i].incomingEdited=false;nodes[i].outgoingEdited=false}
            if kind == .corner {nodes[i].incoming=nodes[i].position;nodes[i].outgoing=nodes[i].position}
        }
        updateAutomaticTangents()
    }
    mutating func translate(_ indices: Set<Int>, by delta: SIMD3<Float>) {
        for i in indices where nodes.indices.contains(i) {
            nodes[i].position+=delta;nodes[i].incoming+=delta;nodes[i].outgoing+=delta
        }
        // Group translation retains all relative handle vectors; only external auto neighbors refresh.
        let original=nodes
        updateAutomaticTangents()
        for i in indices where nodes.indices.contains(i) {nodes[i]=original[i]}
    }
    func point(_ selection: PathSelection) -> SIMD3<Float>? {
        guard nodes.indices.contains(selection.node) else { return nil }
        let n = nodes[selection.node]
        switch selection.part { case .anchor: return n.position; case .incoming: return n.incoming; case .outgoing: return n.outgoing }
    }
    mutating func move(_ selection: PathSelection, to p: SIMD3<Float>) {
        guard nodes.indices.contains(selection.node), p.isFiniteVector else { return }
        let i = selection.node
        switch selection.part {
        case .anchor:
            let delta = p - nodes[i].position
            nodes[i].position = p; nodes[i].incoming += delta; nodes[i].outgoing += delta
        case .incoming, .outgoing:
            nodes[i].kind = .manual
            let center = nodes[i].position
            if selection.part == .incoming { nodes[i].incoming = p; nodes[i].incomingEdited = true }
            else { nodes[i].outgoing = p; nodes[i].outgoingEdited = true }
            let v = p - center
            if nodes[i].smooth, simd_length(v) > 0.00001 {
                if selection.part == .incoming {
                    let length = simd_distance(nodes[i].outgoing, center)
                    nodes[i].outgoing = center - simd_normalize(v) * length
                    nodes[i].outgoingEdited = true
                } else {
                    let length = simd_distance(nodes[i].incoming, center)
                    nodes[i].incoming = center - simd_normalize(v) * length
                    nodes[i].incomingEdited = true
                }
            }
        }
        updateAutomaticTangents()
    }
    mutating func toggleSmooth(at i: Int) {
        guard nodes.indices.contains(i) else { return }
        nodes[i].smooth.toggle()
        if nodes[i].smooth {
            let v = nodes[i].outgoing - nodes[i].position
            if simd_length(v) > 0.00001 {
                let length = simd_distance(nodes[i].incoming, nodes[i].position)
                nodes[i].incoming = nodes[i].position - simd_normalize(v) * length
            } else {
                let incoming = nodes[i].incoming - nodes[i].position
                if simd_length(incoming) > 0.00001 { nodes[i].outgoing = nodes[i].position - simd_normalize(incoming) * simd_length(incoming) }
            }
        }
    }
    mutating func close() -> Bool {
        guard nodes.count >= 3, !closed else { return false }
        let a = nodes[nodes.count - 1].position, b = nodes[0].position
        if !nodes[nodes.count - 1].smooth && !nodes[nodes.count - 1].outgoingEdited { nodes[nodes.count - 1].outgoing = a + (b-a)/3 }
        if !nodes[0].smooth && !nodes[0].incomingEdited { nodes[0].incoming = b - (b-a)/3 }
        closed = true; finished = true
        fill.enabled=true;stroke.enabled=true
        updateAutomaticTangents()
        alignManualSeam()
        return true
    }
    /// Reuse the first anchor and the arriving final handle. Only seam handles may change.
    mutating func closeMergingEndpoints()->Bool {
        guard !closed,nodes.count>=4,simd_distance(nodes[0].position,nodes.last!.position)<0.001 else {return false}
        let last=nodes.removeLast()
        nodes[0].incoming=last.incoming;nodes[0].incomingEdited=last.incomingEdited
        if nodes[0].kind == .corner || last.kind == .corner {nodes[0].kind = .corner}
        else if nodes[0].kind == .manual || last.kind == .manual {nodes[0].kind = .manual}
        return close()
    }
    private mutating func alignManualSeam() {
        guard closed,nodes.first?.kind == .manual else {return}
        let out=nodes[0].outgoing-nodes[0].position,arrival=nodes[0].incoming-nodes[0].position
        guard simd_length(out)>0.00001,simd_length(arrival)>0.00001 else {return}
        nodes[0].incoming=nodes[0].position-simd_normalize(out)*simd_length(arrival)
        nodes[0].incomingEdited=true
    }
    mutating func delete(at i: Int) {
        guard nodes.indices.contains(i) else { return }
        nodes.remove(at: i)
        if nodes.count < 3 { closed = false }
        updateAutomaticTangents()
    }
}
struct BezierDocument: Equatable {
    var paths: [BezierPath] = []
    var draftID: UUID?
    var hiddenSourceIDs:Set<UUID> {
        paths.reduce(into:Set<UUID>()) {ids,path in if case .loft(let loft)=path.construction,!loft.showSources {ids.formUnion(loft.sources)}}
    }
    var nodeCount: Int { paths.reduce(0) { $0 + $1.nodes.count } }
    var draftIndex: Int? { paths.firstIndex { $0.id == draftID } }
    func point(_ selection: PathSelection?) -> SIMD3<Float>? {
        guard let selection, let p = paths.first(where: { $0.id == selection.pathID }) else { return nil }
        return p.point(selection)
    }
}

/// Adaptive De Casteljau: 2 mm world-space flatness target, depth 10, max 1,024 vertices/path.
/// If the error target cannot fit the cap, reject the mutation instead of silently dropping segments.
enum BezierTessellation {
    enum Failure: Error { case budget, invalid }
    static func points(_ path: BezierPath, tolerance: Float = 0.002, limit: Int = 1024) throws -> [SIMD3<Float>] {
        guard !path.nodes.isEmpty else { return [] }
        guard path.nodes.allSatisfy({ $0.position.isFiniteVector && $0.incoming.isFiniteVector && $0.outgoing.isFiniteVector }) else { throw Failure.invalid }
        var result = [path.nodes[0].position]
        func distance(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
            let line = b-a, length = simd_length_squared(line)
            guard length > 0.00000001 else { return simd_distance(p,a) }
            let t = min(1, max(0, simd_dot(p-a,line)/length))
            return simd_distance(p,a+line*t)
        }
        func split(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ level: Int) throws {
            let error = max(distance(b,a,d), distance(c,a,d))
            if error <= tolerance {
                if simd_distance(result.last!,d) >= 0.0001 {
                    guard result.count < limit else { throw Failure.budget }
                    result.append(d)
                }
                return
            }
            guard level < 10 else { throw Failure.budget }
            let ab=(a+b)/2, bc=(b+c)/2, cd=(c+d)/2
            let abc=(ab+bc)/2, bcd=(bc+cd)/2, center=(abc+bcd)/2
            try split(a,ab,abc,center,level+1); try split(center,bcd,cd,d,level+1)
        }
        let segments = path.closed ? path.nodes.count : path.nodes.count - 1
        if segments > 0 {
            for i in 0..<segments {
                let a=path.nodes[i], b=path.nodes[(i+1)%path.nodes.count]
                try split(a.position,a.outgoing,b.incoming,b.position,0)
            }
        }
        return result
    }
}

/// Component selection stays logical: one entire open Fill patch, not its rendering triangles.
enum PathPickMode:String,CaseIterable {case points="点",segments="路径段",surface="曲面"}

enum ObjectInteractionMode:String,CaseIterable {case object="物体模式",edit="编辑模式"}
