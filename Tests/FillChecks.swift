import Foundation
import simd

@main struct FillChecks {
    static func main() throws {
        func near(_ a:SIMD3<Float>,_ b:SIMD3<Float>) {precondition(simd_distance(a,b)<0.00001)}
        let concave:[SIMD3<Float>]=[SIMD3(0,0,0),SIMD3(2,0,0),SIMD3(2,2,0),SIMD3(1,0.7,0),SIMD3(0,2,0)]
        let mesh=try FillGeometry.generate(concave)
        precondition(mesh.indices.count>=9 && mesh.indices.count/3<=SmoothSurface.triangleLimit)
        var area:Float=0
        for i in stride(from:0,to:mesh.indices.count,by:3) {
            let a=mesh.vertices[Int(mesh.indices[i])],b=mesh.vertices[Int(mesh.indices[i+1])],c=mesh.vertices[Int(mesh.indices[i+2])]
            area+=simd_length(simd_cross(b-a,c-a))/2
        }
        precondition(abs(area-2.7)<0.00001,"concave polygon area; no convex fan")
        precondition(FillGeometry.rayHit(mesh,origin:SIMD3(1,0.2,1),direction:SIMD3(0,0,-1)) != nil)
        precondition(FillGeometry.rayHit(mesh,origin:SIMD3(1,0.2,-1),direction:SIMD3(0,0,1)) != nil,"back selection")
        precondition(FillGeometry.rayHit(mesh,origin:SIMD3(1,1.8,1),direction:SIMD3(0,0,-1)) == nil,"concavity is not filled")
        var nonplanar=concave;nonplanar[2].z=0.4;nonplanar[4].z = -0.2
        let patch=try FillGeometry.generate(nonplanar)
        precondition(Array(patch.vertices.prefix(nonplanar.count))==nonplanar,"3D boundary not flattened")
        let doubled=FillGeometry.doubleSided(patch)
        precondition(doubled.vertices.count==2*patch.vertices.count)
        for i in patch.vertices.indices {near(doubled.normals[i],-doubled.normals[i+patch.vertices.count])}
        precondition(doubled.indices.allSatisfy {Int($0)<doubled.vertices.count})
        precondition(doubled.normals.allSatisfy {$0.isFiniteVector && abs(simd_length($0)-1)<0.00001})
        for i in stride(from:0,to:doubled.indices.count,by:3) {
            let a=Int(doubled.indices[i]),b=Int(doubled.indices[i+1]),c=Int(doubled.indices[i+2])
            precondition(simd_dot(simd_cross(doubled.vertices[b]-doubled.vertices[a],doubled.vertices[c]-doubled.vertices[a]),doubled.normals[a]+doubled.normals[b]+doubled.normals[c])>0,"winding agrees with normals")
        }
        let edgeSet=Set(patch.edges.map {UInt64($0.x)<<32|UInt64($0.y)})
        for i in stride(from:0,to:patch.indices.count,by:3) {
            for (a,b) in [(patch.indices[i],patch.indices[i+1]),(patch.indices[i+1],patch.indices[i+2]),(patch.indices[i+2],patch.indices[i])] {
                precondition(edgeSet.contains(UInt64(min(a,b))<<32|UInt64(max(a,b))),"topology exactly covers mesh edges")
            }
        }
        func fails(_ points:[SIMD3<Float>]) {
            do {_=try FillGeometry.generate(points);preconditionFailure("expected invalid contour rejection")} catch {}
        }
        fails([.zero,SIMD3(1,1,0),SIMD3(0,1,0),SIMD3(1,0,0)])
        fails([.zero,SIMD3(1,0,0),SIMD3(2,0.00000001,0)])
        fails([.zero,SIMD3(1,0,0)])
        fails([SIMD3(.nan,0,0),SIMD3(1,0,0),SIMD3(0,1,0)])
        let overBudget=(0..<257).map {i -> SIMD3<Float> in let a=Float(i)*2*Float.pi/257;return SIMD3(cos(a),sin(a),0)}
        fails(overBudget)
        let cleaned=try FillGeometry.generate([concave[0],concave[0]]+Array(concave.dropFirst())+[concave[0]])
        precondition(Array(cleaned.vertices.prefix(concave.count))==concave)
        let rotated=simd_float3x3(simd_quatf(angle:1.2,axis:simd_normalize(SIMD3<Float>(1,2,3))))
        let tilted=try FillGeometry.generate(concave.map {rotated*$0+SIMD3(3,4,5)})
        precondition(tilted.indices.count>=9,"PCA works on tilted plane")
        var path=BezierPath(color:SIMD4(1,0,0,1))
        for p in [SIMD3<Float>(0,0,0),SIMD3(0.2,0,0),SIMD3(0.2,0.2,0.1),SIMD3(0,0.2,0)] {_=path.append(p)}
        precondition(path.nodes.allSatisfy {$0.kind == .automatic})
        let curved=try BezierTessellation.points(path)
        precondition(curved.count>path.nodes.count,"default automatic curvature")
        let snapshot=path,indices:Set<Int>=[1,2],delta=SIMD3<Float>(0.3,0.1,0.4)
        path.translate(indices,by:delta)
        for i in indices {near(path.nodes[i].position,snapshot.nodes[i].position+delta);near(path.nodes[i].incoming-snapshot.nodes[i].incoming,delta);near(path.nodes[i].outgoing-snapshot.nodes[i].outgoing,delta)}
        near(path.nodes[2].position-path.nodes[1].position,snapshot.nodes[2].position-snapshot.nodes[1].position)
        let selected=PathSelection(pathID:path.id,node:2,part:.outgoing)
        path.move(selected,to:path.nodes[2].position+SIMD3(0.1,0.04,0.03))
        let manual=path.nodes[2].outgoing
        _=path.append(SIMD3(-0.2,0.1,0))
        near(path.nodes[2].outgoing,manual)
        precondition(path.nodes[2].kind == .manual,"manual handle not overwritten by auto updates")
        precondition(snapshot != path && snapshot.fill.enabled && snapshot.stroke.enabled)
        var snap=SnapState()
        let id=UUID(),target=SnapTarget(pathID:id,node:0,point:.zero,closure:true)
        precondition(snap.choose([(target,19,0)],enabled:true)==nil)
        precondition(snap.choose([(target,17,0)],enabled:true)==target)
        precondition(snap.choose([(target,25,0.10)],enabled:true)==target)
        precondition(snap.choose([(target,27,0)],enabled:true)==nil)
        precondition(snap.choose([(target,1,0.5)],enabled:true)==nil,"screen overlap at different depth rejected")
        precondition(snap.choose([(target,1,0)],enabled:false)==nil)
        let endpoint=SnapTarget(pathID:UUID(),node:2,point:.zero,closure:false)
        _=snap.choose([(endpoint,10,0)],enabled:true)
        precondition(snap.choose([(endpoint,10,0),(target,15,0)],enabled:true)==target,"closure priority over sticky unrelated endpoint")
        print("PASS: concave/PCA 3D Fill, two-sided winding/normals, ray picking, topology edges, invalid contours, auto/manual tangents, group invariants, Snap hysteresis/depth (not physical touch)")
    }
}
