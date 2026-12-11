import Foundation
import simd

/// PCA parameterization + simple-polygon ear clipping. Boundary vertices retain their 3D positions.
/// A deterministic piecewise triangular patch, NOT a unique or minimal nonplanar surface.
enum FillGeometry {
    enum Failure: String, Error { case tooFew = "至少需要三个不同点"; case degenerate = "轮廓接近直线，暂不显示 Fill"; case overlap = "轮廓投影重叠，调整锚点后重试"; case crossing = "轮廓自交，调整锚点后重试"; case triangulation = "无法生成 Fill，路径仍可编辑"; case budget = "Fill 边界超过 256 点上限"; case invalid = "轮廓坐标无效" }
    struct Geometry {
        let vertices: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let indices: [UInt32] // front only; renderer builds explicit back side
        let edges: [SIMD2<UInt32>]
        var parameterCurves: [[SIMD3<Float>]] = []
        var boundaryCount: Int = 0
        var surfaceIssue: String? = nil
    }
    static func generate(_ samples: [SIMD3<Float>]) throws -> Geometry {
        guard samples.allSatisfy(\.isFiniteVector) else { throw Failure.invalid }
        var p: [SIMD3<Float>] = []
        for v in samples where p.last.map({simd_distance($0,v)>0.0001}) ?? true { p.append(v) }
        if p.count>1,simd_distance(p[0],p.last!)<0.0001 { p.removeLast() }
        guard p.count>=3 else { throw Failure.tooFew }
        guard p.count<=256 else { throw Failure.budget }
        let center=p.reduce(SIMD3<Float>.zero,+)/Float(p.count)
        var a=Array(repeating:Array(repeating:Double(0),count:3),count:3)
        var e=[[1.0,0,0],[0,1.0,0],[0,0,1.0]]
        for point in p { let d=point-center; for i in 0..<3 { for j in 0..<3 { a[i][j]+=Double(d[i])*Double(d[j]) } } }
        for _ in 0..<32 {
            var i=0,j=1
            for x in 0..<3 { for y in (x+1)..<3 { if abs(a[x][y])>abs(a[i][j]) {i=x;j=y} } }
            if abs(a[i][j])<1e-14 {break}
            let t=0.5*atan2(2*a[i][j],a[j][j]-a[i][i]),c=cos(t),s=sin(t)
            var r=[[1.0,0,0],[0,1.0,0],[0,0,1.0]];r[i][i]=c;r[j][j]=c;r[i][j]=s;r[j][i] = -s
            var ar=Array(repeating:Array(repeating:Double(0),count:3),count:3)
            var next=ar,ev=ar
            for x in 0..<3 {for y in 0..<3 {for k in 0..<3 {ar[x][y]+=a[x][k]*r[k][y];ev[x][y]+=e[x][k]*r[k][y]}}}
            for x in 0..<3 {for y in 0..<3 {for k in 0..<3 {next[x][y]+=r[k][x]*ar[k][y]}}}
            a=next;e=ev
        }
        let axis=(0..<3).min {a[$0][$0]<a[$1][$1]}!
        var n=simd_normalize(SIMD3<Float>(Float(e[0][axis]),Float(e[1][axis]),Float(e[2][axis])))
        var newell=SIMD3<Float>.zero
        for i in p.indices {newell+=simd_cross(p[i]-center,p[(i+1)%p.count]-center)}
        if simd_dot(n,newell)<0 {n = -n}
        // Tie parameter axes to the boundary, avoiding a world-axis threshold flip during edits.
        guard let firstDirection=p.dropFirst().map({point -> SIMD3<Float> in
            let delta=point-p[0];return delta-n*simd_dot(delta,n)
        }).first(where:{simd_length_squared($0)>1e-10}) else {throw Failure.degenerate}
        let u=simd_normalize(firstDirection),v=simd_cross(n,u)
        let q=p.map {SIMD2<Float>(simd_dot($0-center,u),simd_dot($0-center,v))}
        let span=max(0.001,p.map {simd_distance($0,center)}.max() ?? 0.001)
        let eps=max(Float(1e-10),span*span*1e-7)
        func cross(_ x:SIMD2<Float>,_ y:SIMD2<Float>)->Float {x.x*y.y-x.y*y.x}
        func area(_ a:SIMD2<Float>,_ b:SIMD2<Float>,_ c:SIMD2<Float>)->Float {cross(b-a,c-a)}
        func on(_ p:SIMD2<Float>,_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Bool {
            abs(area(a,b,p))<=eps && simd_dot(p-a,p-b)<=eps
        }
        for i in q.indices {for j in (i+1)..<q.count {
            let adjacent=j==i+1 || (i==0 && j==q.count-1)
            if !adjacent && simd_distance(q[i],q[j])<max(0.00001,span*1e-5) {throw Failure.overlap}
            if adjacent {continue}
            let a=q[i],b=q[(i+1)%q.count],c=q[j],d=q[(j+1)%q.count]
            let ab1=area(a,b,c),ab2=area(a,b,d),cd1=area(c,d,a),cd2=area(c,d,b)
            if (ab1*ab2 < -eps*eps && cd1*cd2 < -eps*eps) || on(c,a,b) || on(d,a,b) || on(a,c,d) || on(b,c,d) {throw Failure.crossing}
        }}
        var signed:Float=0
        for i in q.indices {signed+=cross(q[i],q[(i+1)%q.count])}
        guard abs(signed)>eps*Float(q.count) else {throw Failure.degenerate}
        let orientation:Float=signed>0 ? 1 : -1
        var remaining=Array(p.indices),indices:[UInt32]=[]
        while remaining.count>3 {
            var ear:Int?
            for k in remaining.indices {
                let i=remaining[(k+remaining.count-1)%remaining.count],j=remaining[k],l=remaining[(k+1)%remaining.count]
                guard area(q[i],q[j],q[l])*orientation>eps else {continue}
                let contains=remaining.contains {h in
                    if h==i || h==j || h==l {return false}
                    return area(q[i],q[j],q[h])*orientation >= -eps && area(q[j],q[l],q[h])*orientation >= -eps && area(q[l],q[i],q[h])*orientation >= -eps
                }
                if !contains {ear=k;indices += [UInt32(i),UInt32(j),UInt32(l)];break}
            }
            guard let ear else {throw Failure.triangulation}
            remaining.remove(at:ear)
        }
        guard remaining.count==3,abs(area(q[remaining[0]],q[remaining[1]],q[remaining[2]]))>eps else {throw Failure.degenerate}
        indices += remaining.map(UInt32.init)
        var normals=Array(repeating:SIMD3<Float>.zero,count:p.count),edgeSet=Set<UInt64>(),edges:[SIMD2<UInt32>]=[]
        for i in stride(from:0,to:indices.count,by:3) {
            let a=Int(indices[i]),b=Int(indices[i+1]),c=Int(indices[i+2])
            let face=simd_cross(p[b]-p[a],p[c]-p[a])
            guard face.isFiniteVector,simd_length_squared(face)>1e-16 else {throw Failure.degenerate}
            for h in [a,b,c] {normals[h]+=face}
            for (x,y) in [(a,b),(b,c),(c,a)] {
                let lo=UInt32(min(x,y)),hi=UInt32(max(x,y)),key=UInt64(lo)<<32|UInt64(hi)
                if edgeSet.insert(key).inserted {edges.append(SIMD2(lo,hi))}
            }
        }
        normals=normals.map {simd_length_squared($0)>1e-16 ? simd_normalize($0):n}
        do {
            let surface=try SmoothSurface.build(boundary:p,uv:q,triangles:indices)
            return Geometry(vertices:surface.vertices,normals:surface.normals,indices:surface.indices,edges:surface.edges,
                            parameterCurves:surface.curves,boundaryCount:p.count,
                            surfaceIssue:surface.limited ? "曲面已达细分精度上限，暂不显示参数线" : (surface.networkUnavailable ? "此轮廓暂不支持稳定参数线，保留平滑 Fill":nil))
        } catch {
            return Geometry(vertices:p,normals:normals,indices:indices,edges:edges,boundaryCount:p.count,
                            surfaceIssue:"此轮廓暂不支持平滑曲面，保留边界填充")
        }
    }
    static func doubleSided(_ front: Geometry) -> Geometry {
        let count=UInt32(front.vertices.count)
        var indices=front.indices
        for i in stride(from:0,to:front.indices.count,by:3) {indices += [front.indices[i]+count,front.indices[i+2]+count,front.indices[i+1]+count]}
        return Geometry(vertices:front.vertices+front.vertices,normals:front.normals+front.normals.map {-($0)},indices:indices,edges:front.edges,parameterCurves:front.parameterCurves,boundaryCount:front.boundaryCount,surfaceIssue:front.surfaceIssue)
    }
    static func rayHit(_ geometry: Geometry, origin: SIMD3<Float>, direction: SIMD3<Float>) -> Float? {
        var best=Float.infinity
        for i in stride(from:0,to:geometry.indices.count,by:3) {
            let a=geometry.vertices[Int(geometry.indices[i])],b=geometry.vertices[Int(geometry.indices[i+1])],c=geometry.vertices[Int(geometry.indices[i+2])]
            let edge1=b-a,edge2=c-a,h=simd_cross(direction,edge2),det=simd_dot(edge1,h)
            if abs(det)<1e-8 {continue}
            let inv=1/det,s=origin-a,u=simd_dot(s,h)*inv
            if u<0 || u>1 {continue}
            let q=simd_cross(s,edge1),v=simd_dot(direction,q)*inv
            if v<0 || u+v>1 {continue}
            let t=simd_dot(edge2,q)*inv
            if t>0 {best=min(best,t)}
        }
        return best.isFinite ? best:nil
    }
}
