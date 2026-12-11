import Foundation
import simd

struct SolidFace:Equatable {
    let id:Int
    var boundary:[UInt32]
    var triangles:[UInt32]
}
struct SolidProfile:Equatable {
    var nodes:[BezierNode],closed:Bool,curveStrength:Float,preset:PresetDefinition?
    init(_ path:BezierPath) {nodes=path.nodes;closed=path.closed;curveStrength=path.curveStrength;preset=path.preset}
    mutating func transform(_ matrix:simd_float4x4,scale:Float) {
        nodes=ObjectTransforms.nodes(nodes,matrix:matrix)
        if var p=preset {p.frame.center=ObjectTransforms.point(p.frame.center,matrix:matrix);p.frame.u=simd_normalize((matrix*SIMD4(p.frame.u,0)).xyz);p.frame.v=simd_normalize((matrix*SIMD4(p.frame.v,0)).xyz);p.width*=scale;p.height*=scale;preset=p}
    }
}
struct SolidDefinition:Equatable {
    var vertices:[SIMD3<Float>],faces:[SolidFace]
    var source:SolidProfile?
    var sweepDirection:SIMD3<Float>?,sweepDistance:Float?
    var regionSeams: [[UInt32]] = []
    mutating func transform(_ matrix:simd_float4x4,scale:Float) {
        vertices=vertices.map {ObjectTransforms.point($0,matrix:matrix)}
        source?.transform(matrix,scale:scale)
        if let d=sweepDirection {sweepDirection=simd_normalize((matrix*SIMD4(d,0)).xyz)}
        if let d=sweepDistance {sweepDistance=d*scale}
    }
}
enum SolidFailure:String,Error {
    case disk="曲面必须是单一边界、无洞且连接的圆盘"
    case direction="当前方向使曲面投影折叠或退化，请换一个方向"
    case crossing="当前方向的边界投影自交，已保留上次有效预览"
    case distance="挤出距离须为 ±0.001–4 m，不能为零"
    case degenerate="挤出会产生零体积或退化侧面，已保留上次有效预览"
    case topology="实体边界或绕向无效，原对象已保留"
    case budget="实体超过顶点、面或三角形上限，请简化源轮廓"
    case planarFace="区域挤出要求平面逻辑面"
    case outwardOnly="区域挤出距离须为 0.001–4 m，朝外"
    case overlap="无法确认沿该面朝外挤出不会与原实体重叠"
}
enum SweepDirection:String,CaseIterable {case normal="曲面参考法向",x="世界 X",y="世界 Y",z="世界 Z"}
/// Canonical welded topology, independent of face-normal/display duplication.
enum SolidTopology {
    static let vertexLimit=4096,triangleLimit=6144,faceLimit=512
    static func edge(_ a:UInt32,_ b:UInt32)->UInt64 {UInt64(min(a,b))<<32|UInt64(max(a,b))}
    static func normal(_ face:SolidFace,_ solid:SolidDefinition)->SIMD3<Float>? {
        var n=SIMD3<Float>.zero
        for i in stride(from:0,to:face.triangles.count,by:3) {let a=solid.vertices[Int(face.triangles[i])],b=solid.vertices[Int(face.triangles[i+1])],c=solid.vertices[Int(face.triangles[i+2])];n+=simd_cross(b-a,c-a)}
        return simd_length(n)>1e-10 ? simd_normalize(n):nil
    }
    static func validate(_ solid:SolidDefinition)throws {
        guard solid.vertices.count<=vertexLimit,solid.faces.count<=faceLimit,solid.faces.reduce(0,{$0+$1.triangles.count/3})<=triangleLimit else {throw SolidFailure.budget}
        guard solid.vertices.count>=4,solid.vertices.allSatisfy(\.isFiniteVector),Set(solid.faces.map(\.id)).count==solid.faces.count else {throw SolidFailure.topology}
        var pairs:[UInt64:[(UInt32,UInt32)]]=[:],used=Set<UInt32>(),adj:[UInt32:Set<UInt32>]=[:]
        let center=solid.vertices.reduce(SIMD3<Float>.zero,+)/Float(solid.vertices.count)
        var volume:Double=0
        for face in solid.faces {
            guard face.triangles.count%3==0,!face.triangles.isEmpty,face.triangles.allSatisfy({Int($0)<solid.vertices.count}) else {throw SolidFailure.topology}
            for i in stride(from:0,to:face.triangles.count,by:3) {
                let a=face.triangles[i],b=face.triangles[i+1],c=face.triangles[i+2]
                let x=solid.vertices[Int(a)]-center,y=solid.vertices[Int(b)]-center,z=solid.vertices[Int(c)]-center
                guard simd_length(simd_cross(y-x,z-x))>1e-10 else {throw SolidFailure.degenerate}
                volume+=Double(simd_dot(x,simd_cross(y,z)))/6
                for (p,q) in [(a,b),(b,c),(c,a)] {pairs[edge(p,q),default:[]].append((p,q));used.insert(p);adj[p,default:[]].insert(q);adj[q,default:[]].insert(p)}
            }
        }
        guard volume>1e-9 else {throw SolidFailure.degenerate}
        for pair in pairs.values {guard pair.count==2,pair[0].0==pair[1].1,pair[0].1==pair[1].0 else {throw SolidFailure.topology}}
        let faces=solid.faces.reduce(0,{$0+$1.triangles.count/3})
        guard used.count==solid.vertices.count,used.count-pairs.count+faces==2 else {throw SolidFailure.topology}
        var visited:Set<UInt32>=[],stack:[UInt32]=[0]
        while let p=stack.popLast() {if visited.insert(p).inserted {stack += Array(adj[p] ?? [])}}
        guard visited==used else {throw SolidFailure.topology}
    }
    static func geometry(_ solid:SolidDefinition,faceID:Int?=nil)throws->FillGeometry.Geometry {
        if faceID==nil {try validate(solid)}
        var vertices:[SIMD3<Float>]=[],normals:[SIMD3<Float>]=[],indices:[UInt32]=[],edges:[SIMD2<UInt32>]=[]
        for face in solid.faces where faceID==nil || face.id==faceID {
            var map:[UInt32:UInt32]=[:]
            let ids=Set(face.triangles).sorted()
            for id in ids {map[id]=UInt32(vertices.count);vertices.append(solid.vertices[Int(id)]);normals.append(.zero)}
            for i in stride(from:0,to:face.triangles.count,by:3) {
                let a=map[face.triangles[i]]!,b=map[face.triangles[i+1]]!,c=map[face.triangles[i+2]]!
                let n=simd_cross(vertices[Int(b)]-vertices[Int(a)],vertices[Int(c)]-vertices[Int(a)])
                indices += [a,b,c];for v in [a,b,c] {normals[Int(v)]+=n}
            }
            for i in face.boundary.indices {if let a=map[face.boundary[i]],let b=map[face.boundary[(i+1)%face.boundary.count]] {edges.append(SIMD2(a,b))}}
        }
        guard vertices.count<=vertexLimit,indices.count/3<=triangleLimit else {throw SolidFailure.budget}
        normals=normals.map {simd_length($0)>1e-12 ? simd_normalize($0):SIMD3(0,1,0)}
        return FillGeometry.Geometry(vertices:vertices,normals:normals,indices:indices,edges:edges)
    }
    static func outlines(_ solid:SolidDefinition)->[[SIMD3<Float>]] {
        var lines=solid.faces.filter {$0.id<2}.map {f in f.boundary.map {solid.vertices[Int($0)]}+[solid.vertices[Int(f.boundary[0])]]}
        for ring in solid.regionSeams where !ring.isEmpty {
            lines.append(ring.map {solid.vertices[Int($0)]} + [solid.vertices[Int(ring[0])]])
        }
        var sides:[UInt64:[Int]]=[:]
        for (i,face) in solid.faces.enumerated() where face.id>=2 {for j in face.boundary.indices {sides[edge(face.boundary[j],face.boundary[(j+1)%face.boundary.count]),default:[]].append(i)}}
        for (key,faces) in sides where faces.count==2 {
            if let a=normal(solid.faces[faces[0]],solid),let b=normal(solid.faces[faces[1]],solid),simd_dot(a,b)<0.866 {
                lines.append([solid.vertices[Int(key>>32)],solid.vertices[Int(key & 0xffffffff)]])
            }
        }
        return lines
    }
    static func hit(_ solid:SolidDefinition,origin:SIMD3<Float>,ray:SIMD3<Float>)->(Int,Float)? {
        var result:(Int,Float)?
        for face in solid.faces {
            let mesh=FillGeometry.Geometry(vertices:solid.vertices,normals:[],indices:face.triangles,edges:[])
            if let t=FillGeometry.rayHit(mesh,origin:origin,direction:ray),t>0.001,t<(result?.1 ?? .infinity) {result=(face.id,t)}
        }
        return result
    }
    /// Certify a disk and an injective projection: oriented nondegenerate triangles + simple
    /// projected boundary give a graph along direction. Translating that graph cannot self-cross.
    static func boundary(_ mesh:FillGeometry.Geometry,direction:SIMD3<Float>)throws->[UInt32] {
        guard mesh.vertices.count<=vertexLimit,mesh.indices.count/3<=triangleLimit,mesh.indices.count%3==0,mesh.vertices.allSatisfy(\.isFiniteVector),simd_length(direction)>0.99 else {throw SolidFailure.disk}
        var pairs:[UInt64:[(UInt32,UInt32)]]=[:],links:[UInt32:[(UInt32,UInt32)]]=[:],sign:Float=0,used=Set<UInt32>()
        let dir=simd_normalize(direction)
        for i in stride(from:0,to:mesh.indices.count,by:3) {
            let a=mesh.indices[i],b=mesh.indices[i+1],c=mesh.indices[i+2]
            guard [a,b,c].allSatisfy({Int($0)<mesh.vertices.count}) else {throw SolidFailure.disk}
            let n=simd_cross(mesh.vertices[Int(b)]-mesh.vertices[Int(a)],mesh.vertices[Int(c)]-mesh.vertices[Int(a)])
            let dot=simd_dot(n,dir)
            guard simd_length(n)>1e-10,abs(dot)>simd_length(n)*0.0001 else {throw SolidFailure.direction}
            if sign==0 {sign=dot>0 ? 1:-1};guard dot*sign>0 else {throw SolidFailure.direction}
            for (p,q,r) in [(a,b,c),(b,c,a),(c,a,b)] {pairs[edge(p,q),default:[]].append((p,q));links[p,default:[]].append((q,r));used.insert(p)}
        }
        guard used.count==mesh.vertices.count else {throw SolidFailure.disk}
        var next:[UInt32:UInt32]=[:],boundaryVertices=Set<UInt32>()
        for pair in pairs.values {
            if pair.count==1 {guard next[pair[0].0]==nil else {throw SolidFailure.disk};next[pair[0].0]=pair[0].1;boundaryVertices.insert(pair[0].0)}
            else {guard pair.count==2,pair[0].0==pair[1].1,pair[0].1==pair[1].0 else {throw SolidFailure.disk}}
        }
        var connected:Set<UInt32>=[],todo:[UInt32]=[used.first ?? 0]
        while let v=todo.popLast() {if connected.insert(v).inserted {todo += (links[v] ?? []).flatMap {[$0.0,$0.1]}}}
        guard connected==used else {throw SolidFailure.disk}
        guard let start=next.keys.min(),next.count>=3,used.count-pairs.count+mesh.indices.count/3==1 else {throw SolidFailure.disk}
        var ring:[UInt32]=[],p=start
        repeat {guard ring.count<next.count,let q=next[p] else {throw SolidFailure.disk};ring.append(p);p=q} while p != start
        guard ring.count==next.count else {throw SolidFailure.disk}
        // Vertex links must be one path on boundary / one cycle internally (reject pinches).
        for (v,edges) in links {
            var graph:[UInt32:[UInt32]]=[:]
            for (a,b) in edges {graph[a,default:[]].append(b);graph[b,default:[]].append(a)}
            let ones=graph.values.filter {$0.count==1}.count
            guard graph.values.allSatisfy({$0.count==1 || $0.count==2}),ones==(boundaryVertices.contains(v) ? 2:0),let first=graph.keys.first else {throw SolidFailure.disk}
            var visited:Set<UInt32>=[],stack=[first]
            while let a=stack.popLast() {if visited.insert(a).inserted {stack += graph[a] ?? []}}
            guard visited.count==graph.count else {throw SolidFailure.disk}
        }
        let u=simd_normalize(simd_cross(dir,abs(dir.y)<0.8 ? SIMD3(0,1,0):SIMD3(1,0,0))),v=simd_cross(dir,u),origin=mesh.vertices[Int(start)]
        let q=ring.map {i -> SIMD2<Float> in let d=mesh.vertices[Int(i)]-origin;return SIMD2(simd_dot(d,u),simd_dot(d,v))}
        func cross(_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Float {a.x*b.y-a.y*b.x}
        func on(_ p:SIMD2<Float>,_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Bool {abs(cross(b-a,p-a))<1e-8 && simd_dot(p-a,p-b)<=1e-8}
        for i in q.indices {
            guard simd_distance(q[i],q[(i+1)%q.count])>0.00001 else {throw SolidFailure.direction}
            for j in (i+1)..<q.count where j != i+1 && !(i==0 && j==q.count-1) {
                let a=q[i],b=q[(i+1)%q.count],c=q[j],d=q[(j+1)%q.count]
                if cross(b-a,c-a)*cross(b-a,d-a)<0 && cross(d-c,a-c)*cross(d-c,b-c)<0 || on(c,a,b) || on(d,a,b) || on(a,c,d) || on(b,c,d) {throw SolidFailure.crossing}
            }
        }
        return ring
    }
    static func sweep(mesh:FillGeometry.Geometry,direction:SIMD3<Float>,distance:Float,source:SolidProfile?)throws->SolidDefinition {
        guard distance.isFinite,abs(distance)>=0.001,abs(distance)<=4 else {throw SolidFailure.distance}
        let dir=simd_normalize(direction),ring=try boundary(mesh,direction:dir),n=UInt32(mesh.vertices.count),offset=dir*distance
        guard ring.count+2<=faceLimit,mesh.vertices.count*2+ring.count*4<=vertexLimit,mesh.indices.count/3*2+ring.count*2<=triangleLimit else {throw SolidFailure.budget}
        let a=mesh.vertices[Int(mesh.indices[0])],b=mesh.vertices[Int(mesh.indices[1])],c=mesh.vertices[Int(mesh.indices[2])],positive=simd_dot(simd_cross(b-a,c-a),offset)>0
        func flipped(_ t:[UInt32])->[UInt32] {var out:[UInt32]=[];out.reserveCapacity(t.count);for i in stride(from:0,to:t.count,by:3) {out.append(t[i]);out.append(t[i+2]);out.append(t[i+1])};return out}
        var faces=[SolidFace(id:0,boundary:positive ? Array(ring.reversed()):ring,triangles:positive ? flipped(mesh.indices):mesh.indices),SolidFace(id:1,boundary:(positive ? ring:Array(ring.reversed())).map {$0+n},triangles:(positive ? mesh.indices:flipped(mesh.indices)).map {$0+n})]
        for i in ring.indices {let a=ring[i],b=ring[(i+1)%ring.count];let loop:[UInt32]=[a,b,b+n,a+n],t:[UInt32]=[a,b,b+n,a,b+n,a+n];faces.append(SolidFace(id:i+2,boundary:positive ? loop:Array(loop.reversed()),triangles:positive ? t:flipped(t)))}
        let solid=SolidDefinition(vertices:mesh.vertices+mesh.vertices.map {$0+offset},faces:faces,source:source,sweepDirection:dir,sweepDistance:distance)
        try validate(solid);_ = try geometry(solid)
        guard outlines(solid).reduce(0,{$0+$1.count*8+2})<=8194 else {throw SolidFailure.budget}
        return solid
    }
    static func fromPlanar(_ path:BezierPath,distance:Float)throws->SolidDefinition {
        let contour=try PlanarContour(path)
        return try sweep(mesh:contour.cap,direction:contour.frame.normal,distance:distance,source:SolidProfile(path))
    }
    static func from(_ path:BezierPath)throws->SolidDefinition {
        switch path.construction {case .solid(let solid):return solid;case .extrusion(let d):return try fromPlanar(path,distance:d);default:throw SolidFailure.topology}
    }
    static func isBox(_ solid:SolidDefinition)->Bool {
        guard solid.vertices.count==8,solid.faces.count==6,solid.faces.allSatisfy({$0.boundary.count==4}) else {return false}
        let normals=solid.faces.compactMap {normal($0,solid)}
        return normals.count==6 && normals.allSatisfy {a in normals.allSatisfy {b in let d=abs(simd_dot(a,b));return d<0.0001 || d>0.9999}}
    }
    static func nextFaceID(_ solid: SolidDefinition) -> Int { (solid.faces.map(\.id).max() ?? -1) + 1 }

    static func extrudeFace(_ solid: SolidDefinition, id: Int, distance: Float) throws -> SolidDefinition {
        guard distance.isFinite, (0.001...4).contains(distance) else { throw SolidFailure.outwardOnly }
        guard let face=solid.faces.first(where:{$0.id==id}),face.boundary.count>=3,
              let direction=normal(face,solid) else { throw SolidFailure.planarFace }
        let origin=solid.vertices[Int(face.boundary[0])]
        let planeTolerance:Float=0.00001
        let faceVertices=Set(face.triangles)
        guard faceVertices.allSatisfy({abs(simd_dot(solid.vertices[Int($0)]-origin,direction))<=planeTolerance})
        else { throw SolidFailure.planarFace }

        // A supporting plane certifies that the new prism's exterior half-space
        // is free of the old solid. Reject inward and ambiguous intersections.
        guard solid.vertices.allSatisfy({simd_dot($0-origin,direction)<=planeTolerance})
        else { throw SolidFailure.overlap }
        let edgeCount=face.boundary.count
        guard solid.faces.count+edgeCount<=faceLimit,
              solid.faces.reduce(0,{$0+$1.triangles.count/3})+2*edgeCount<=triangleLimit
        else { throw SolidFailure.budget }

        var next=solid
        let capID=nextFaceID(solid)
        next.sweepDirection=nil;next.sweepDistance=nil
        next.faces.removeAll {$0.id==id}
        var translated:[UInt32:UInt32]=[:]
        for index in faceVertices.sorted() {
            translated[index]=UInt32(next.vertices.count)
            next.vertices.append(solid.vertices[Int(index)]+direction*distance)
        }
        next.faces.append(SolidFace(id:capID,boundary:face.boundary.map {translated[$0]!},
                                    triangles:face.triangles.map {translated[$0]!}))
        for i in face.boundary.indices {
            let a=face.boundary[i],b=face.boundary[(i+1)%edgeCount]
            let topA=translated[a]!,topB=translated[b]!
            next.faces.append(SolidFace(id:capID+1+i,boundary:[a,b,topB,topA],
                                        triangles:[a,b,topB,a,topB,topA]))
        }
        next.regionSeams.append(face.boundary)

        // Old cap-only interior vertices have no incident surface after replacement.
        let used=Set(next.faces.flatMap(\.triangles)).sorted()
        if used.count != next.vertices.count {
            let compactIndices=Dictionary(uniqueKeysWithValues:used.enumerated().map {($0.element,UInt32($0.offset))})
            next.vertices=used.map {next.vertices[Int($0)]}
            for index in next.faces.indices {
                next.faces[index].boundary=next.faces[index].boundary.map {compactIndices[$0]!}
                next.faces[index].triangles=next.faces[index].triangles.map {compactIndices[$0]!}
            }
            next.regionSeams=next.regionSeams.map {$0.compactMap {compactIndices[$0]}}.filter {$0.count>=3}
        }
        _ = try geometry(next)
        guard outlines(next).reduce(0,{$0+$1.count*8+2})<=8194 else {throw SolidFailure.budget}
        return next
    }

}

/// Capability access for the shared object envelope; solid topology is not Bezier data.
enum ObjectComponentAccess {
    static func modes(_ path:BezierPath,validFill:Bool)->[PathPickMode] {
        if path.construction != nil {return validFill && (try? SolidTopology.from(path)) != nil ? [.surface]:[]}
        var modes:[PathPickMode]=[]
        if path.preset==nil,!path.nodes.isEmpty {modes.append(.points)}
        if path.preset==nil,path.nodes.count>=2 {modes.append(.segments)}
        if validFill {modes.append(.surface)}
        return modes
    }
}
