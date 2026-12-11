import Foundation
import simd

@main struct ModelingChecks {
    static func main() throws {
        func near(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ message:String) {precondition(simd_distance(a,b)<0.00001,message)}
        func preset(_ kind:PresetKind,_ center:SIMD3<Float>,sides:Int=6,width:Float=0.4,height:Float=0.4)->BezierPath {
            var p=BezierPath(color:SIMD4(1,0,0,1))
            p.preset=PresetDefinition(kind:kind,width:width,height:height,sides:sides,frame:ObjectFrame(center:center,u:SIMD3(1,0,0),v:SIMD3(0,1,0)))
            p.rebuildPreset();return p
        }
        func valid(_ mesh:FillGeometry.Geometry) {
            precondition(mesh.vertices.count<=ModelingGeometry.vertexLimit)
            precondition(mesh.indices.count/3<=ModelingGeometry.triangleLimit)
            precondition(mesh.indices.allSatisfy {Int($0)<mesh.vertices.count})
            precondition(mesh.vertices.allSatisfy(\.isFiniteVector) && mesh.normals.allSatisfy {$0.isFiniteVector && abs(simd_length($0)-1)<0.0001})
            for i in stride(from:0,to:mesh.indices.count,by:3) {
                let a=Int(mesh.indices[i]),b=Int(mesh.indices[i+1]),c=Int(mesh.indices[i+2]),n=simd_cross(mesh.vertices[b]-mesh.vertices[a],mesh.vertices[c]-mesh.vertices[a])
                precondition(simd_dot(n,mesh.normals[a]+mesh.normals[b]+mesh.normals[c])>0,"outward winding agrees with normals")
            }
        }
        func volume(_ mesh:FillGeometry.Geometry)->Float {
            var total:Float=0
            for i in stride(from:0,to:mesh.indices.count,by:3) {
                total+=simd_dot(mesh.vertices[Int(mesh.indices[i])],simd_cross(mesh.vertices[Int(mesh.indices[i+1])],mesh.vertices[Int(mesh.indices[i+2])]))/6
            }
            return total
        }
        let circle=preset(.ellipse,.zero)
        precondition(circle.nodes.count==4 && circle.nodes.allSatisfy {$0.kind == .manual},"cubic representation, not a sparse polygon")
        for p in try BezierTessellation.points(circle,tolerance:0.001) {precondition(abs(simd_length(p)-0.2)<0.0001)}
        let rectangle=preset(.rectangle,.zero,width:0.4,height:0.2)
        let before=rectangle
        var moved=rectangle
        let rotation=ObjectTransforms.matrix(pivot:.zero,kind:.rotate,axis:SIMD3(0,0,1),value:90)
        ObjectTransforms.apply(rotation,to:&moved)
        near(moved.nodes[0].position,SIMD3(0.1,-0.2,0),"world rotation")
        near(moved.preset!.frame.u,SIMD3(0,1,0),"local frame rotates with object")
        var other=preset(.rectangle,SIMD3(1,0,0),width:0.4,height:0.2)
        var first=rectangle
        let scale=ObjectTransforms.matrix(pivot:SIMD3(0.5,0,0),kind:.scale,axis:SIMD3(1,0,0),value:2)
        ObjectTransforms.apply(scale,to:&first,scale:2);ObjectTransforms.apply(scale,to:&other,scale:2)
        near(other.preset!.frame.center-first.preset!.frame.center,SIMD3(2,0,0),"group common-center relation")
        precondition(before==rectangle && first != rectangle,"value history snapshot")
        precondition(!ObjectTransforms.validScale(0) && !ObjectTransforms.validScale(-1) && !ObjectTransforms.validScale(.nan))
        for d:Float in [0.3,-0.3] {
            let built=try ModelingGeometry.extrude(rectangle,distance:d);valid(built.geometry)
            precondition(abs(volume(built.geometry)-0.4*0.2*abs(d))<0.00001,"signed extrusion caps/sides")
        }
        var concave=BezierPath(color:SIMD4(1,0,0,1))
        for v in [SIMD3<Float>(0,0,0),SIMD3(0.2,0,0),SIMD3(0.2,0.2,0),SIMD3(0.1,0.07,0),SIMD3(0,0.2,0)] {var n=BezierNode(v);n.kind = .corner;concave.nodes.append(n)}
        concave.closed=true;concave.finished=true
        let c=try ModelingGeometry.extrude(concave,distance:0.3);valid(c.geometry)
        var reversed=concave;reversed.nodes.reverse()
        for d:Float in [0.3,-0.3] {
            let back=try ModelingGeometry.extrude(reversed,distance:d);valid(back.geometry)
            precondition(abs(volume(back.geometry)-0.027*abs(d))<0.00001,"caps respect both windings and signed normal")
        }
        for bad:Float in [0,0.0001,4.1,.nan] {
            do {_=try ModelingGeometry.extrude(rectangle,distance:bad);preconditionFailure("distance guard")} catch ModelingFailure.distance {}
        }
        var crossed=rectangle;crossed.preset=nil;crossed.nodes.swapAt(1,2)
        do {_=try ModelingGeometry.extrude(crossed,distance:0.3);preconditionFailure("self crossing contour")} catch {}

        precondition(abs(volume(c.geometry)-0.027*0.3)<0.00001,"concave cap, no convex fan")
        var nonplanar=rectangle;nonplanar.preset=nil;nonplanar.nodes[0].position.z=0.02
        do {_=try ModelingGeometry.extrude(nonplanar,distance:0.2);preconditionFailure("reject nonplanar input")} catch {}
        let top=preset(.ellipse,SIMD3(0,0,0.4),width:0.6,height:0.5)
        try ModelingGeometry.compatible(circle,top)
        var loft=LoftDefinition(sources:[circle.id,top.id],first:ContourSnapshot(circle),second:ContourSnapshot(top));loft.caps=true
        let ellipseLoft=try ModelingGeometry.loft(loft,color:circle.color);valid(ellipseLoft.geometry)
        precondition(volume(ellipseLoft.geometry)>0)
        var opposite=loft;opposite.second.nodes.reverse()
        for i in opposite.second.nodes.indices {let handle=opposite.second.nodes[i].incoming;opposite.second.nodes[i].incoming=opposite.second.nodes[i].outgoing;opposite.second.nodes[i].outgoing=handle}
        let oppositeMesh=try ModelingGeometry.loft(opposite,color:circle.color);valid(oppositeMesh.geometry)
        precondition(volume(oppositeMesh.geometry)>0,"opposite winding cap orientation")
        var collapsed=loft;collapsed.offset=48
        do {_=try ModelingGeometry.loft(collapsed,color:circle.color);preconditionFailure("half-turn collapse")} catch ModelingFailure.correspondence {}

        let smallCircle=preset(.ellipse,.zero,width:0.02,height:0.02),smallTop=preset(.ellipse,SIMD3(0,0,0.02),width:0.03,height:0.03)
        let smallLoft=LoftDefinition(sources:[smallCircle.id,smallTop.id],first:ContourSnapshot(smallCircle),second:ContourSnapshot(smallTop))
        valid(try ModelingGeometry.loft(smallLoft,color:circle.color).geometry)
        var reversedOrder=loft;reversedOrder.first=loft.second;reversedOrder.second=loft.first
        let reversedMesh=try ModelingGeometry.loft(reversedOrder,color:circle.color);precondition(volume(reversedMesh.geometry)>0,"negative plane separation")
        let triangle=preset(.polygon,.zero,sides:3),hex=preset(.polygon,SIMD3(0.05,0.02,0.4),sides:6,width:0.5,height:0.5)
        try ModelingGeometry.compatible(triangle,hex)
        var bridge=LoftDefinition(sources:[triangle.id,hex.id],first:ContourSnapshot(triangle),second:ContourSnapshot(hex));bridge.caps=true
        let built=try ModelingGeometry.loft(bridge,color:triangle.color);valid(built.geometry)
        for n in triangle.nodes+hex.nodes {precondition(built.geometry.vertices.contains {simd_distance($0,n.position)<0.00001},"triangle/hex key corners retained")}
        precondition(volume(built.geometry)>0)
        let seven=preset(.polygon,SIMD3(0,0,0.4),sides:7)
        do {try ModelingGeometry.compatible(rectangle,seven);preconditionFailure("unsupported rectangle/7 pair")} catch ModelingFailure.pair {}
        do {try ModelingGeometry.compatible(circle,preset(.ellipse,.zero));preconditionFailure("same plane")} catch ModelingFailure.parallel {}
        // Exact De Casteljau split, including z, freezes affected handles rather than auto reshaping.
        var path=BezierPath(color:SIMD4(1,0,0,1));path.nodes=[BezierNode(.zero),BezierNode(SIMD3(0.4,0,0))]
        path.nodes[0].outgoing=SIMD3(0.1,0.2,0.1);path.nodes[1].incoming=SIMD3(0.3,0.1,-0.1)
        let original=path
        func cubic(_ a:BezierNode,_ b:BezierNode,_ t:Float)->SIMD3<Float> {let s:Float=1-t;let p0=a.position*(s*s*s),p1=a.outgoing*(3*s*s*t);let p2=b.incoming*(3*s*t*t),p3=b.position*(t*t*t);return (p0+p1)+(p2+p3)}
        let split:Float=0.37
        precondition(path.insertAnchor(segment:0,t:split))
        for i in 0...100 {
            let t=Float(i)/100,q=t<=split ? cubic(path.nodes[0],path.nodes[1],t/split):cubic(path.nodes[1],path.nodes[2],(t-split)/(1-split))
            near(cubic(original.nodes[0],original.nodes[1],t),q,"shape preserved at insertion")
        }
        var grid=ReferenceGrid(camera:matrix_identity_float4x4,distance:0.35);grid.yaw=0.7;grid.origin.y = -1.2;grid.halfExtent=4
        near(grid.axes[1],SIMD3(0,1,0),"gravity vertical after heading calibration")
        let copy=grid
        _=ReferenceGrid(camera:simd_float4x4(simd_quatf(angle:1,axis:SIMD3(0,1,0))),distance:1)
        precondition(grid==copy && grid.latticeLines().count<100 && grid.latticeLines(dense:true).count<500,"pinned world data stays fixed, bounded extent")
        print("PASS: calibrated gravity grid, cubic presets, group transforms, positive scale guard, concave +/- extrusion, bounded circle and triangle/hex loft, unsupported pairs, exact 3D path insertion (not touch tests)")
    }
}
