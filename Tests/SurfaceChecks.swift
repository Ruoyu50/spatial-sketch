import Foundation
import simd

@main struct SurfaceChecks {
    static func main() throws {
        let saddle:[SIMD3<Float>]=[SIMD3(-0.3,-0.3,0.12),SIMD3(0.3,-0.3,-0.12),SIMD3(0.3,0.3,0.12),SIMD3(-0.3,0.3,-0.12)]
        let uv=saddle.map {SIMD2($0.x,$0.y)}
        let center=try SmoothSurface.position(.zero,boundary:saddle,uv:uv)
        precondition(abs(center.z)<0.00001,"continuous interpolation removes old diagonal tent height")
        let mesh=try FillGeometry.generate(saddle)
        precondition(Array(mesh.vertices.prefix(4))==saddle,"fixed original boundary")
        precondition(mesh.vertices.count>4 && mesh.vertices.count<=SmoothSurface.vertexLimit)
        precondition(mesh.indices.count/3<=SmoothSurface.triangleLimit)
        precondition(!mesh.parameterCurves.isEmpty,"curved parameter network")
        precondition(mesh.surfaceIssue==nil,"ordinary saddle meets precision target")
        precondition(mesh.vertices.contains {abs($0.x)<0.00001 && abs($0.y)<0.00001 && abs($0.z)<0.00001},"actual geometry has smooth interior, not only normals")
        precondition(mesh.normals.allSatisfy {$0.isFiniteVector && abs(simd_length($0)-1)<0.0001})
        let count=mesh.parameterCurves.reduce(0) {$0+max(0,$1.count-1)}
        precondition(count<=SmoothSurface.parameterSegmentLimit)
        // Every sampled curve point is less than 1 mm from its supporting rendered triangle.
        func pointToTriangle(_ p:SIMD3<Float>,_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ c:SIMD3<Float>)->Float {
            let ab=b-a,ac=c-a,normal=simd_normalize(simd_cross(ab,ac)),height=simd_dot(p-a,normal),q=p-normal*height
            let d00=simd_dot(ab,ab),d01=simd_dot(ab,ac),d11=simd_dot(ac,ac),v=q-a,d20=simd_dot(v,ab),d21=simd_dot(v,ac),den=d00*d11-d01*d01
            if abs(den)>1e-15 {
                let y=(d11*d20-d01*d21)/den,z=(d00*d21-d01*d20)/den
                if min(y,min(z,1-y-z)) >= -0.0001 {return abs(height)}
            }
            func segment(_ a:SIMD3<Float>,_ b:SIMD3<Float>)->Float {let d=b-a,t=min(1,max(0,simd_dot(p-a,d)/max(1e-15,simd_length_squared(d))));return simd_distance(p,a+d*t)}
            return min(segment(a,b),min(segment(b,c),segment(c,a)))
        }
        for curve in mesh.parameterCurves {
            for p in curve {
                var distance=Float.infinity
                for i in stride(from:0,to:mesh.indices.count,by:3) {
                    distance=min(distance,pointToTriangle(p,mesh.vertices[Int(mesh.indices[i])],mesh.vertices[Int(mesh.indices[i+1])],mesh.vertices[Int(mesh.indices[i+2])]))
                }
                precondition(distance<0.0011,"parameter curve stays on Fill within display offset")
            }
        }
        let concave:[SIMD3<Float>]=[.zero,SIMD3(0.4,0,0),SIMD3(0.4,0.4,0),SIMD3(0.2,0.1,0),SIMD3(0,0.4,0)]
        let flat=try FillGeometry.generate(concave)
        precondition(flat.vertices.allSatisfy {abs($0.z)<0.00001})
        precondition(!flat.parameterCurves.isEmpty)
        let long=(0..<128).map {i -> SIMD3<Float> in let t=Float(i)*2*Float.pi/128;return SIMD3(cos(t)*0.25,sin(t)*0.25,0.03*sin(2*t))}
        let extended=try FillGeometry.generate(long+[long[0]])
        precondition(Array(extended.vertices.prefix(long.count))==long,"closed seam preserves all 3D boundary samples")
        precondition(extended.vertices.count<=SmoothSurface.vertexLimit)
        precondition(extended.indices.allSatisfy {Int($0)<extended.vertices.count})
        for i in stride(from:0,to:extended.indices.count,by:3) {
            let a=Int(extended.indices[i]),b=Int(extended.indices[i+1]),c=Int(extended.indices[i+2])
            let face=simd_cross(extended.vertices[b]-extended.vertices[a],extended.vertices[c]-extended.vertices[a])
            precondition(face.isFiniteVector && simd_dot(face,extended.normals[a]+extended.normals[b]+extended.normals[c])>0,"no local flips")
        }
        var camera=matrix_identity_float4x4
        let grid=ReferenceGrid(camera:camera,distance:0.35)
        precondition(grid.latticeLines().count<100 && grid.latticeLines(dense:true).count<500 && grid.axes.count==3,"bounded full 3D lattice")
        let point=grid.nearest(grid.origin+SIMD3(0.11,0.19,-0.21))!
        precondition(simd_distance(point,grid.origin+SIMD3(0.1,0.2,-0.2))<0.00001,"all three spatial coordinates snapped")
        camera.columns.0=SIMD4(0,0,-1,0);camera.columns.2=SIMD4(1,0,0,0)
        precondition(grid.axes==ReferenceGrid(camera:camera,distance:0.35).axes,"world axes do not follow camera orientation")
        print("PASS: actual curved interior, fixed boundary, concave/long/closed contours, bounded surface/parameter curves on mesh, normals/flips, full 3D grid (not physical rendering tests)")
    }
}
