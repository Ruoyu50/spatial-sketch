import Foundation
import simd

enum PresetKind:String,CaseIterable {case ellipse="圆 / 椭圆",rectangle="矩形 / 正方形",polygon="正多边形"}
enum PlacementDirection:String,CaseIterable {case view="面向视角",horizontal="水平",vertical="垂直"}
enum TransformKind:String,CaseIterable {case move="移动",rotate="旋转",scale="等比缩放"}
enum TransformAxis:String,CaseIterable {case free="自由",x="X",y="Y",z="Z"}
enum CoordinateSpace:String,CaseIterable {case world="世界坐标",local="对象局部坐标",view="视图坐标"}
enum BackgroundMode:String,CaseIterable {case camera="相机 AR",studio="无限工作室"}
struct ObjectFrame:Equatable {
    var center:SIMD3<Float>,u:SIMD3<Float>,v:SIMD3<Float>
    var normal:SIMD3<Float> {simd_normalize(simd_cross(u,v))}
    var basis:simd_float3x3 {simd_float3x3(u,v,normal)}
    func point(_ x:Float,_ y:Float)->SIMD3<Float> {center+u*x+v*y}
    init(center:SIMD3<Float>,camera:simd_float4x4,direction:PlacementDirection,angle:Float=0) {
        self.center=center
        switch direction {
        case .view:u=camera.columns.0.xyz;v=camera.columns.1.xyz
        case .horizontal:u=SIMD3(1,0,0);v=SIMD3(0,0,-1)
        case .vertical:
            let f=camera.columns.0.xyz,h=SIMD3<Float>(f.x,0,f.z)
            u=simd_length(h)>0.001 ? simd_normalize(h):SIMD3(1,0,0);v=SIMD3(0,1,0)
        }
        let a=u,b=v;u=a*cos(angle)+b*sin(angle);v = -a*sin(angle)+b*cos(angle)
    }
    init(center:SIMD3<Float>,u:SIMD3<Float>,v:SIMD3<Float>) {self.center=center;self.u=u;self.v=v}
}
struct PresetDefinition:Equatable {
    var kind:PresetKind = .ellipse
    var width:Float=0.3,height:Float=0.3
    var sides:Int=6
    var frame:ObjectFrame
    func nodes() -> [BezierNode] {
        func node(_ x:Float,_ y:Float)->BezierNode {var n=BezierNode(frame.point(x,y));n.kind = .corner;return n}
        let rx=width/2,ry=height/2
        if kind == .ellipse {
            let k:Float=0.5522847498307936
            var result:[BezierNode]=[]
            for i in 0..<4 {
                let a=Float(i)*Float.pi/2,c=cos(a),s=sin(a)
                var n=node(rx*c,ry*s)
                let tangent=frame.u*(-rx*s*k)+frame.v*(ry*c*k)
                n.incoming=n.position-tangent;n.outgoing=n.position+tangent
                n.kind = .manual;n.incomingEdited=true;n.outgoingEdited=true;result.append(n)
            }
            return result
        }
        if kind == .rectangle {return [node(-rx,-ry),node(rx,-ry),node(rx,ry),node(-rx,ry)]}
        return (0..<min(12,max(3,sides))).map {i in let a=Float(i)*2*Float.pi/Float(sides);return node(rx*cos(a),ry*sin(a))}
    }
}
struct ContourSnapshot:Equatable {
    var nodes:[BezierNode]
    var kind:PresetKind?
    var sides:Int
    init(_ path:BezierPath) {nodes=path.nodes;kind=path.preset?.kind;sides=path.preset?.kind == .rectangle ? 4:(path.preset?.sides ?? path.nodes.count)}
    func path(color:SIMD4<Float> = SIMD4(1,1,1,1)) -> BezierPath {var p=BezierPath(color:color);p.nodes=nodes;p.closed=true;p.finished=true;return p}
}
struct LoftDefinition:Equatable {
    var sources:[UUID]
    var first:ContourSnapshot,second:ContourSnapshot
    var offset:Int=0
    var steps:Int=6
    var caps=false
    var showSources=false
    var transform=matrix_identity_float4x4
}
enum Construction:Equatable {case extrusion(Float);case loft(LoftDefinition);case solid(SolidDefinition)}
struct ModelingMesh {
    var geometry:FillGeometry.Geometry
    var strokeLines:[[SIMD3<Float>]]
}
enum ModelingFailure:String,Error {
    case closed="请先使用闭合轮廓"
    case crossing="轮廓自交或边界重叠，请调整路径后挤出"
    case degenerate="轮廓点不足或接近直线，无法挤出"
    case planar="仅支持共面轮廓；当前轮廓偏离平面"
    case invalid="轮廓无效、自交或退化，原对象已保留"
    case distance="挤出距离必须在 -4 至 4 m 且非零"
    case parallel="放样需要不同的平行轮廓平面"
    case pair="此轮廓组合暂不支持放样"
    case correspondence="对应关系造成退化或扭转，请调整起点偏移"
    case budget="生成网格达到资源上限"
}
struct PlanarContour {
    let points:[SIMD3<Float>],frame:ObjectFrame,cap:FillGeometry.Geometry
    init(_ path:BezierPath) throws {
        guard path.closed else {throw ModelingFailure.closed}
        guard path.nodes.count>=3 else {throw ModelingFailure.degenerate}
        let samples=try BezierTessellation.points(path,tolerance:0.001,limit:257)
        var points=samples
        if points.count>1,simd_distance(points[0],points.last!)<0.0001 {points.removeLast()}
        guard (3...256).contains(points.count) else {throw ModelingFailure.budget}
        let center=points.reduce(SIMD3<Float>.zero,+)/Float(points.count)
        var n=SIMD3<Float>.zero
        for i in points.indices {n+=simd_cross(points[i]-center,points[(i+1)%points.count]-center)}
        guard simd_length(n)>0.000001 else {
            do {_=try FillGeometry.generate(points)} catch {throw Self.reason(error)}
            throw ModelingFailure.degenerate
        }
        n=simd_normalize(n)
        guard points.allSatisfy({abs(simd_dot($0-center,n))<=0.0005}),path.nodes.allSatisfy({abs(simd_dot($0.incoming-center,n))<=0.0005 && abs(simd_dot($0.outgoing-center,n))<=0.0005}) else {throw ModelingFailure.planar}
        let u=simd_normalize(points[1]-points[0]),v=simd_cross(n,u)
        self.points=points;frame=ObjectFrame(center:center,u:u,v:v)
        do {cap=try FillGeometry.generate(points)} catch {throw Self.reason(error)}
    }
    private static func reason(_ error:Error)->ModelingFailure {
        guard let failure=error as? FillGeometry.Failure else {return .invalid}
        switch failure {case .crossing,.overlap:return .crossing;case .tooFew,.degenerate:return .degenerate;case .budget:return .budget;default:return .invalid}
    }
}
enum ModelingGeometry {
    static let vertexLimit=4096,triangleLimit=6144
    private struct Builder {
        var vertices:[SIMD3<Float>]=[],normals:[SIMD3<Float>]=[],indices:[UInt32]=[]
        mutating func triangle(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ c:SIMD3<Float>) throws {
            let cross=simd_cross(b-a,c-a)
            guard cross.isFiniteVector,simd_length(cross)>1e-9 else {throw ModelingFailure.correspondence}
            let n=simd_normalize(cross),base=UInt32(vertices.count)
            vertices += [a,b,c];normals += [n,n,n];indices += [base,base+1,base+2]
        }
        mutating func cap(_ geometry:FillGeometry.Geometry,offset:SIMD3<Float>,reverse:Bool) throws {
            for i in stride(from:0,to:geometry.indices.count,by:3) {
                let a=geometry.vertices[Int(geometry.indices[i])]+offset,b=geometry.vertices[Int(geometry.indices[i+1])]+offset,c=geometry.vertices[Int(geometry.indices[i+2])]+offset
                try triangle(a,reverse ? c:b,reverse ? b:c)
            }
        }
        func finish(curves:[[SIMD3<Float>]]) throws -> FillGeometry.Geometry {
            guard vertices.count<=vertexLimit,indices.count/3<=triangleLimit else {throw ModelingFailure.budget}
            var seen=Set<UInt64>(),edges:[SIMD2<UInt32>]=[]
            for i in stride(from:0,to:indices.count,by:3) {for (a,b) in [(indices[i],indices[i+1]),(indices[i+1],indices[i+2]),(indices[i+2],indices[i])] {
                let lo=min(a,b),hi=max(a,b),key=UInt64(lo)<<32|UInt64(hi)
                if seen.insert(key).inserted {edges.append(SIMD2(lo,hi))}
            }}
            return FillGeometry.Geometry(vertices:vertices,normals:normals,indices:indices,edges:edges,parameterCurves:curves)
        }
    }
    static func generate(_ path:BezierPath) throws -> ModelingMesh {
        guard let construction=path.construction else {throw ModelingFailure.invalid}
        switch construction {case .extrusion(let distance):return try extrude(path,distance:distance);case .loft(let definition):return try loft(definition,color:path.color);case .solid(let solid):let geometry=try SolidTopology.geometry(solid);return ModelingMesh(geometry:geometry,strokeLines:SolidTopology.outlines(solid))}
    }
    static func extrude(_ path:BezierPath,distance:Float) throws -> ModelingMesh {
        guard distance.isFinite,abs(distance)>=0.001,abs(distance)<=4 else {throw ModelingFailure.distance}
        let contour=try PlanarContour(path),p=contour.points,offset=contour.frame.normal*distance
        var mesh=Builder()
        try mesh.cap(contour.cap,offset:.zero,reverse:simd_dot(contour.cap.normals[0],offset)>0)
        try mesh.cap(contour.cap,offset:offset,reverse:simd_dot(contour.cap.normals[0],offset)<0)
        for i in p.indices {
            let j=(i+1)%p.count,a=p[i],b=p[j],c=b+offset,d=a+offset
            if distance>0 {try mesh.triangle(a,b,c);try mesh.triangle(a,c,d)} else {try mesh.triangle(a,c,b);try mesh.triangle(a,d,c)}
        }
        var lines=[p+[p[0]],p.map {$0+offset}+[p[0]+offset]]
        if path.preset?.kind != .ellipse {for n in path.nodes where n.kind == .corner {lines.append([n.position,n.position+offset])}}
        return ModelingMesh(geometry:try mesh.finish(curves:[]),strokeLines:lines)
    }
    static func compatible(_ a:BezierPath,_ b:BezierPath) throws {
        guard a.id != b.id,a.construction==nil,b.construction==nil,let first=a.preset,let second=b.preset else {throw ModelingFailure.pair}
        let ellipses=first.kind == .ellipse && second.kind == .ellipse
        let sa=first.kind == .rectangle ? 4:first.sides,sb=second.kind == .rectangle ? 4:second.sides
        let polygons=first.kind != .ellipse && second.kind != .ellipse && (sa==sb || Set([sa,sb])==Set([3,6]))
        guard ellipses || polygons else {throw ModelingFailure.pair}
        let p=try PlanarContour(a),q=try PlanarContour(b)
        guard abs(simd_dot(p.frame.normal,q.frame.normal))>0.9994,abs(simd_dot(q.frame.center-p.frame.center,p.frame.normal))>=0.01 else {throw ModelingFailure.parallel}
    }
    static func loft(_ definition:LoftDefinition,color:SIMD4<Float>) throws -> ModelingMesh {
        var a=definition.first.path(color:color),b=definition.second.path(color:color)
        a.nodes=ObjectTransforms.nodes(a.nodes,matrix:definition.transform);b.nodes=ObjectTransforms.nodes(b.nodes,matrix:definition.transform)
        let first=try PlanarContour(a),second=try PlanarContour(b)
        guard abs(simd_dot(first.frame.normal,second.frame.normal))>0.9994 else {throw ModelingFailure.parallel}
        let separation=simd_dot(second.frame.center-first.frame.center,first.frame.normal)
        guard abs(separation)>=0.01 else {throw ModelingFailure.parallel}
        let ellipses=definition.first.kind == .ellipse && definition.second.kind == .ellipse
        let sa=definition.first.sides,sb=definition.second.sides
        guard ellipses || (definition.first.kind != .ellipse && definition.second.kind != .ellipse && (sa==sb || Set([sa,sb])==Set([3,6]))) else {throw ModelingFailure.pair}
        let sectors=ellipses ? 12:max(sa,sb),count=sectors*8
        func sample(_ section:ContourSnapshot,_ path:BezierPath,_ contour:PlanarContour)->[SIMD3<Float>] {
            if section.kind == .ellipse {return arcSamples(contour.points,count:count)}
            return (0..<count).map {i in
                let s=Float(i)*Float(path.nodes.count)/Float(count),edge=Int(s),t=s-Float(edge)
                return path.nodes[edge%path.nodes.count].position*(1-t)+path.nodes[(edge+1)%path.nodes.count].position*t
            }
        }
        let bottom=sample(definition.first,a,first)
        var top=sample(definition.second,b,second)
        if simd_dot(first.frame.normal,second.frame.normal)<0 {top=[top[0]]+Array(top.dropFirst().reversed())}
        let candidateStep=ellipses ? 1:8
        var shift=0,best=Float.infinity
        for candidate in stride(from:0,to:count,by:candidateStep) {
            var cost:Float=0
            for i in 0..<count {
                let v=bottom[i]-first.frame.center,w=top[(i+candidate)%count]-second.frame.center
                cost+=simd_length_squared(simd_normalize(v)-simd_normalize(w))
            }
            if cost<best {best=cost;shift=candidate}
        }
        shift=(shift+definition.offset*candidateStep)%count;if shift<0 {shift+=count}
        top=(0..<count).map {top[($0+shift)%count]}
        let steps=min(8,max(1,definition.steps)),normal=first.frame.normal*(separation>0 ? 1:-1)
        var rings:[[SIMD3<Float>]]=[]
        for level in 0...steps {
            let t=Float(level)/Float(steps),ring=(0..<count).map {bottom[$0]*(1-t)+top[$0]*t}
            let center=ring.reduce(SIMD3<Float>.zero,+)/Float(count)
            var area=SIMD3<Float>.zero
            for i in 0..<count {area+=simd_cross(ring[i]-center,ring[(i+1)%count]-center)}
            guard simd_dot(area,first.frame.normal)>0.00001 else {throw ModelingFailure.correspondence}
            rings.append(ring)
        }
        var mesh=Builder()
        for level in 0..<steps {for i in 0..<count {
            let j=(i+1)%count,a=rings[level][i],b=rings[level][j],c=rings[level+1][j],d=rings[level+1][i]
            let t=(Float(level)+0.5)/Float(steps),center=first.frame.center*(1-t)+second.frame.center*t
            let difference=(a+b+c+d)/4-center,radial=difference-first.frame.normal*simd_dot(difference,first.frame.normal)
            let face=simd_cross(b-a,c-a)*(separation>0 ? 1:-1)
            guard simd_length_squared(face)>1e-18,simd_length_squared(radial)>1e-12,simd_dot(simd_normalize(face),simd_normalize(radial))>0.0001 else {throw ModelingFailure.correspondence}
            if separation>0 {try mesh.triangle(a,b,c);try mesh.triangle(a,c,d)} else {try mesh.triangle(a,c,b);try mesh.triangle(a,d,c)}
        }}
        if definition.caps {
            // Caps follow the correspondence samples, including inserted triangle-to-hexagon edge divisions.
            let bottomCap=try FillGeometry.generate(bottom),topCap=try FillGeometry.generate(top)
            try mesh.cap(bottomCap,offset:.zero,reverse:simd_dot(bottomCap.normals[0],normal)>0)
            try mesh.cap(topCap,offset:.zero,reverse:simd_dot(topCap.normals[0],normal)<0)
        }
        var lines=[bottom+[bottom[0]],top+[top[0]]]
        if !ellipses {for i in stride(from:0,to:count,by:8) {lines.append(rings.map {$0[i]})}}
        return ModelingMesh(geometry:try mesh.finish(curves:[]),strokeLines:lines)
    }
    static func arcSamples(_ p:[SIMD3<Float>],count:Int)->[SIMD3<Float>] {
        var distances:[Float]=[0]
        for i in p.indices {distances.append(distances.last!+simd_distance(p[i],p[(i+1)%p.count]))}
        var edge=0
        return (0..<count).map {i in
            let target=distances.last!*Float(i)/Float(count)
            while edge+1<p.count && distances[edge+1]<target {edge+=1}
            let t=(target-distances[edge])/max(0.000001,distances[edge+1]-distances[edge])
            return p[edge]*(1-t)+p[(edge+1)%p.count]*t
        }
    }
}
enum ObjectTransforms {
    static func validScale(_ value:Float)->Bool {value.isFinite && (0.05...20).contains(value)}
    static func point(_ p:SIMD3<Float>,matrix:simd_float4x4)->SIMD3<Float> {(matrix*SIMD4(p,1)).xyz}
    static func nodes(_ nodes:[BezierNode],matrix:simd_float4x4)->[BezierNode] {
        nodes.map {node in var n=node;n.position=point(n.position,matrix:matrix);n.incoming=point(n.incoming,matrix:matrix);n.outgoing=point(n.outgoing,matrix:matrix);return n}
    }
    static func matrix(pivot:SIMD3<Float>,kind:TransformKind,axis:SIMD3<Float>,value:Float,translation:SIMD3<Float>?=nil)->simd_float4x4 {
        var result=matrix_identity_float4x4
        if kind == .move {result.columns.3=SIMD4(translation ?? axis*value,1);return result}
        if kind == .rotate {result=simd_float4x4(simd_quatf(angle:value*Float.pi/180,axis:simd_normalize(axis)))}
        else {result.columns.0.x=value;result.columns.1.y=value;result.columns.2.z=value}
        let transformed=(result*SIMD4(pivot,0)).xyz
        result.columns.3=SIMD4(pivot-transformed,1)
        return result
    }
    static func apply(_ matrix:simd_float4x4,to path:inout BezierPath,scale:Float=1) {
        let basis=path.localBasis ?? path.preset?.frame.basis ?? (try? PlanarContour(path).frame.basis) ?? matrix_identity_float3x3
        path.localBasis=simd_float3x3(simd_normalize((matrix*SIMD4(basis.columns.0,0)).xyz),simd_normalize((matrix*SIMD4(basis.columns.1,0)).xyz),simd_normalize((matrix*SIMD4(basis.columns.2,0)).xyz))
        if var preset=path.preset {
            preset.frame.center=point(preset.frame.center,matrix:matrix)
            preset.frame.u=simd_normalize((matrix*SIMD4(preset.frame.u,0)).xyz)
            preset.frame.v=simd_normalize((matrix*SIMD4(preset.frame.v,0)).xyz)
            preset.width*=scale;preset.height*=scale;path.preset=preset;path.nodes=preset.nodes()
        } else {path.nodes=nodes(path.nodes,matrix:matrix)}
        if let construction=path.construction {
            switch construction {case .solid(var solid):solid.transform(matrix,scale:scale);path.construction = .solid(solid)
            case .extrusion(let distance):path.construction = .extrusion(distance*scale)
            case .loft(var loft):loft.transform=matrix*loft.transform;path.construction = .loft(loft);path.nodes=nodes(loft.first.nodes,matrix:loft.transform)}
        }
        path.stroke.width*=scale
    }
}

/// Position constraints are checked before all object transform entry points.
enum ObjectPositionPolicy {
    static func allows(_ paths:[BezierPath],ids:Set<UUID>,kind:TransformKind)->Bool {
        let pinned=paths.contains {ids.contains($0.id) && $0.positionPin != nil}
        return !pinned || (ids.count==1 && kind != .move)
    }
}

/// Shared preflight messages; geometric extrusion implementation remains unchanged.
enum ExtrusionEligibility {
    static func reason(path:BezierPath?,selectionCount:Int,validFill:Bool)->String? {
        guard selectionCount<=1 else {return "挤出一次处理一个轮廓，请切回单选"}
        guard let path else {return "请先选择一个闭合轮廓"}
        if case .loft=path.construction {return "放样结果请编辑源轮廓，不能直接挤出"}
        guard path.closed else {return "开放路径不能平面挤出，请先闭合路径"}
        guard path.fill.enabled else {return "请先开启 Fill，再挤出轮廓"}
        do {_=try PlanarContour(path)}
        catch {return (error as? ModelingFailure)?.rawValue ?? "轮廓采样超出上限，请减少复杂度"}
        return validFill ? nil:"当前 Fill 无效，请调整轮廓后重试"
    }
}
