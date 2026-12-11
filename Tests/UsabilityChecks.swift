import Foundation
import simd

@main struct UsabilityChecks {
    static func main() throws {
        var p=BezierPath(color:SIMD4(1,0,0,1))
        p.nodes=[BezierNode(SIMD3(0,0,1)),BezierNode(SIMD3(0.6,0.1,1.2))]
        p.nodes[0].outgoing=SIMD3(0.1,0.5,1.1);p.nodes[1].incoming=SIMD3(0.4,-0.3,0.9)
        func project(_ p:SIMD3<Float>)->SIMD2<Float>? {p.z>0 ? SIMD2(p.x/p.z*500,p.y/p.z*500):nil}
        let target:Float=0.273
        let world=CurveInteraction.point(p.nodes[0],p.nodes[1],t:target)
        let hit=CurveInteraction.hit(p,screen:project(world)!,project:project,depth:{$0.z})!
        precondition(hit.segment==0 && abs(hit.t-target)<0.0001,"perspective hit returns actual cubic t, not midpoint")
        let original=p
        precondition(p.insertAnchor(segment:hit.segment,t:hit.t))
        for i in 0...100 {
            let t=Float(i)/100,split=hit.t
            let q=t<=split ? CurveInteraction.point(p.nodes[0],p.nodes[1],t:t/split):CurveInteraction.point(p.nodes[1],p.nodes[2],t:(t-split)/(1-split))
            precondition(simd_distance(q,CurveInteraction.point(original.nodes[0],original.nodes[1],t:t))<0.00001,"shape exactly retained in 3D")
        }
        precondition(CurveInteraction.hit(p,screen:SIMD2(800,800),project:project,depth:{$0.z})==nil)
        // Two screen-overlapping segments: nearer depth wins, restricted to this object's nodes.
        var crossing=BezierPath(color:p.color)
        for v in [SIMD3<Float>(-0.2,0,1),SIMD3(0.2,0,1),SIMD3(0.4,0.4,2),SIMD3(-0.4,0,2),SIMD3(0.4,0,2)] {var n=BezierNode(v);n.kind = .corner;crossing.nodes.append(n)}
        let near=CurveInteraction.hit(crossing,screen:.zero,project:project,depth:{$0.z})!
        precondition(near.segment==0 && abs(near.world.z-1)<0.0001)
        // Closed last-to-first segment split.
        var closed=BezierPath(color:p.color)
        closed.nodes=[BezierNode(SIMD3(0,0,1)),BezierNode(SIMD3(0.3,0,1)),BezierNode(SIMD3(0,0.3,1))]
        for i in closed.nodes.indices {closed.nodes[i].kind = .corner}
        closed.closed=true;closed.finished=true
        let seamBefore=closed
        precondition(closed.insertAnchor(segment:2,t:0.2) && closed.nodes.count==4)
        for i in 0...100 {
            let t=Float(i)/100,q=t<=0.2 ? CurveInteraction.point(closed.nodes[2],closed.nodes[3],t:t/0.2):CurveInteraction.point(closed.nodes[3],closed.nodes[0],t:(t-0.2)/0.8)
            precondition(simd_distance(q,CurveInteraction.point(seamBefore.nodes[2],seamBefore.nodes[0],t:t))<0.00001)
        }
        // Open path with coincident endpoints becomes formally closed with one reused seam point.
        var loop=BezierPath(color:p.color)
        for v in [SIMD3<Float>(0,0,1),SIMD3(0.2,0,1),SIMD3(0.2,0.2,1),SIMD3(0,0.2,1),SIMD3(0,0,1)] {loop.nodes.append(BezierNode(v))}
        loop.nodes[2].kind = .manual;loop.nodes[2].incoming=SIMD3(0.1,0.18,1);loop.nodes[2].outgoing=SIMD3(0.25,0.23,1);loop.nodes[2].incomingEdited=true;loop.nodes[2].outgoingEdited=true
        let untouched=loop.nodes[2]
        precondition(loop.closeMergingEndpoints() && loop.closed && loop.nodes.count==4)
        precondition(loop.nodes[2]==untouched,"unrelated manual handles remain untouched")
        let incoming=simd_normalize(loop.nodes[0].position-loop.nodes[0].incoming),outgoing=simd_normalize(loop.nodes[0].outgoing-loop.nodes[0].position)
        precondition(simd_dot(incoming,outgoing)>0.9999,"automatic seam tangent is continuous")
        var manual=BezierPath(color:p.color);manual.nodes=loop.nodes;manual.nodes.append(loop.nodes[0]);manual.nodes[0].kind = .manual;manual.nodes[0].outgoing=manual.nodes[0].position+SIMD3(0.08,0,0);manual.nodes[4].incoming=manual.nodes[4].position+SIMD3(0.01,0.03,0);manual.nodes[4].kind = .manual
        let incomingLength=simd_distance(manual.nodes[4].incoming,manual.nodes[4].position)
        precondition(manual.closeMergingEndpoints())
        precondition(abs(simd_distance(manual.nodes[0].incoming,manual.nodes[0].position)-incomingLength)<0.00001,"manual seam incoming length retained")
        precondition(simd_dot(simd_normalize(manual.nodes[0].position-manual.nodes[0].incoming),simd_normalize(manual.nodes[0].outgoing-manual.nodes[0].position))>0.9999)
        var corner=BezierPath(color:p.color);corner.nodes=loop.nodes;corner.nodes.append(loop.nodes[0]);corner.nodes[0].kind = .corner
        precondition(corner.closeMergingEndpoints() && corner.nodes[0].kind == .corner)
        var grid=ReferenceGrid(camera:matrix_identity_float4x4,distance:0.35)
        for (extent,step):(Float,Float) in [(2,0.5),(4,1),(8,2),(16,4)] {
            grid.halfExtent=extent;precondition(grid.mainSpacing==step)
            let sparse=grid.latticeLines(),dense=grid.latticeLines(dense:true)
            precondition(sparse.count<100 && dense.count<500 && dense.count>sparse.count)
            precondition((sparse+dense).allSatisfy {$0.0.y>=grid.origin.y-0.0001 && $0.1.y>=grid.origin.y-0.0001},"no below-floor guide geometry")
            let snap=grid.nearest(grid.origin+SIMD3(0.11,0.19,-0.21))!
            precondition(simd_distance(snap,grid.origin+SIMD3(0.1,0.2,-0.2))<0.00001,"Snap remains 10 cm, independent of coarse spacing")
        }
        let suite="ARBrush.GuideTest.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==0.8)
        defaults.set(0.17,forKey:ReferenceAppearance.opacityKey)
        precondition(ReferenceAppearance.loadOpacity(defaults:UserDefaults(suiteName:suite)!)==0.17)
        defaults.set(0,forKey:ReferenceAppearance.opacityKey);precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==0)
        defaults.set(2,forKey:ReferenceAppearance.opacityKey);precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==1)
        print("PASS: perspective arbitrary-t insertion/shape retention, overlap depth, closed-segment split, merged seam/auto/manual/corner rules, bounded above-floor grid/spacing/Snap, opacity persistence (not touch or usability acceptance)")
    }
}
