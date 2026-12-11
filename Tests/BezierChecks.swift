import Foundation
import simd

@main struct BezierChecks {
    static func main() throws {
        func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>) { precondition(simd_distance(a,b)<0.00001) }
        var p=BezierPath(color:SIMD4(1,0,0,1))
        precondition(p.append(.zero))
        precondition(!p.append(.zero))
        precondition(p.append(SIMD3(0.3,0,0)))
        var points=try BezierTessellation.points(p)
        near(points.first!, .zero); near(points.last!,SIMD3(0.3,0,0))
        precondition(points.allSatisfy { abs($0.y)<0.00001 && abs($0.z)<0.00001 },"default straight")
        let node=PathSelection(pathID:p.id,node:0,part:.anchor)
        let handle=PathSelection(pathID:p.id,node:0,part:.outgoing)
        let before=p
        p.move(handle,to:SIMD3(0.1,0.2,0.2))
        points=try BezierTessellation.points(p)
        precondition(points.count>2 && points.count<=1024,"3D adaptive curve")
        near(p.nodes[0].position,.zero)
        let old=p.nodes[0]
        p.move(node,to:SIMD3(1,2,3))
        near(p.nodes[0].outgoing-old.outgoing,SIMD3(1,2,3))
        near(p.nodes[0].incoming-old.incoming,SIMD3(1,2,3))
        // Smooth preserves opposing length, not symmetric length.
        p.nodes[0].incoming=p.nodes[0].position-SIMD3(0.05,0,0)
        p.setKind(.manual,at:[0])
        p.move(handle,to:p.nodes[0].position+SIMD3(0,0.3,0))
        near(p.nodes[0].incoming,p.nodes[0].position-SIMD3(0,0.05,0))
        precondition(abs(simd_distance(p.nodes[0].position,p.nodes[0].outgoing)-0.3)<0.00001)
        precondition(abs(simd_distance(p.nodes[0].position,p.nodes[0].incoming)-0.05)<0.00001)
        var custom=BezierPath(color:SIMD4(1,0,0,1))
        _=custom.append(.zero)
        let customHandle=PathSelection(pathID:custom.id,node:0,part:.outgoing)
        custom.move(customHandle,to:SIMD3(0,0.2,0))
        _=custom.append(SIMD3(0.3,0,0))
        near(custom.nodes[0].outgoing,SIMD3(0,0.2,0))
        var closed=before
        precondition(!closed.close(),"need three anchors")
        precondition(closed.append(SIMD3(0.3,0.3,0.1)))
        precondition(closed.close())
        points=try BezierTessellation.points(closed)
        near(points.first!,points.last!)
        precondition(!closed.append(SIMD3(1,0,0)))
        closed.delete(at:1)
        precondition(!closed.closed && closed.nodes.count==2,"delete reopens degenerate closed path")
        closed.delete(at:0); closed.delete(at:0)
        precondition(closed.nodes.isEmpty)
        // Value snapshots do not mutate when the live path is edited; basis for drag cancel/undo.
        var doc=BezierDocument(paths:[before],draftID:before.id)
        let snapshot=doc
        doc.paths[0].move(handle,to:SIMD3(0.1,0.2,0))
        precondition(snapshot.paths[0]==before && doc != snapshot)
        doc=snapshot; precondition(doc==snapshot)
        var capped=before
        capped.finished=false
        for i in 2..<64 { precondition(capped.append(SIMD3(Float(i)*0.3,0,0))) }
        precondition(!capped.append(SIMD3(20,0,0)),"node cap")
        var complex=before
        complex.nodes[0].outgoing=SIMD3(0,1,0)
        complex.nodes[1].incoming=SIMD3(0.3,1,0)
        do { _=try BezierTessellation.points(complex,limit:2); preconditionFailure("must reject tessellation overflow") }
        catch BezierTessellation.Failure.budget {}
        complex.nodes[0].outgoing=SIMD3(.nan,0,0)
        do { _=try BezierTessellation.points(complex); preconditionFailure("must reject invalid data") }
        catch BezierTessellation.Failure.invalid {}
        print("PASS: straight/3D cubic, editable world handles, unequal smooth handles, closure/deletion, snapshots, caps and finite validation (not touch tests)")
    }
}
