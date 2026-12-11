import Foundation
import CoreGraphics
import simd

@main struct PenLatticeChecks {
    static func main() throws {
        var gesture=CenterPenGesture()
        precondition(!gesture.down(time:0,point:SIMD2(80,200),depth:0.35))
        precondition(!gesture.up(time:0.08,point:SIMD2(80,200)),"first tap never commits")
        precondition(gesture.down(time:0.2,point:SIMD2(82,202),depth:0.35))
        precondition(gesture.phase == .captured)
        precondition(gesture.up(time:0.28,point:SIMD2(82,202)),"exactly one second-contact commit")
        precondition(!gesture.down(time:1,point:.zero,depth:0.35))
        precondition(abs(gesture.move(time:1.1,point:SIMD2(0,-100))!-0.55)<0.00001)
        precondition(abs(gesture.move(time:1.2,point:SIMD2(0,-100))!-0.55)<0.00001,"relative, never cumulative")
        precondition(gesture.move(time:1.3,point:SIMD2(0,-10000))==8)
        precondition(abs(gesture.move(time:1.4,point:.zero)!-0.35)<0.00001,"boundary naturally resumes")
        precondition(!gesture.up(time:1.5,point:.zero),"depth drag is not a tap even after returning")
        precondition(!gesture.down(time:2,point:.zero,depth:0.55));precondition(!gesture.up(time:2.1,point:.zero))
        precondition(gesture.down(time:2.2,point:.zero,depth:0.55))
        precondition(gesture.move(time:2.51,point:.zero)==nil && gesture.phase == .handles)
        precondition(gesture.move(time:2.6,point:SIMD2(100,100))==nil,"handles never change depth")
        precondition(gesture.up(time:2.7,point:SIMD2(100,100)))
        gesture.cancel();precondition(!gesture.down(time:2.8,point:.zero,depth:0.55))
        gesture.cancel()
        let canvas=UsableCanvas.rect(bounds:CGRect(x:0,y:0,width:400,height:800),top:CGRect(x:12,y:50,width:376,height:80),bottom:CGRect(x:12,y:680,width:376,height:90),rail:CGRect(x:330,y:250,width:60,height:350))
        precondition(canvas==CGRect(x:0,y:130,width:330,height:550))
        precondition(canvas.midX==165 && canvas.midY==405,"center follows actual HUD, not a screen constant")
        let origin=SIMD3<Float>(0,0,0),forward=SIMD3<Float>(0,0,-1)
        let initial=CenterPenProjection.point(origin:origin,ray:forward,distance:0.35)!
        let advanced=CenterPenProjection.point(origin:SIMD3(0,0,-0.2),ray:forward,distance:0.35)!
        precondition(simd_distance(advanced-initial,SIMD3(0,0,-0.2))<0.00001,"phone translation counted exactly once")
        let rotated=CenterPenProjection.point(origin:origin,ray:SIMD3(1,0,0),distance:0.35)!
        precondition(rotated==SIMD3(0.35,0,0),"valid 90-degree rotation is not rejected")
        precondition(CenterPenProjection.point(origin:origin,ray:forward,distance:Float.nan)==nil)
        precondition(CenterPenProjection.point(origin:origin,ray:.zero,distance:0.35)==nil)
        var draft=BezierPath(color:SIMD4(1,0,0,1));precondition(draft.append(SIMD3(0,0,-0.35)))
        let baseline=draft
        let candidate=PenCandidate(baseline:draft,point:SIMD3(0.1,0.1,-0.35),tangent:SIMD3(0.05,0.02,0))
        let preview=candidate.path()!,commit=candidate.path()!
        precondition(preview==commit && draft==baseline && preview.nodes.count==2,"one builder, no formal insertion during preview")
        let manual=preview.nodes[1]
        precondition(manual.kind == .manual && manual.incomingEdited && manual.outgoingEdited)
        precondition(simd_distance(manual.incoming+manual.outgoing,manual.position*2)<0.00001)
        var continuation=commit;precondition(continuation.append(SIMD3(0.2,0.1,-0.35)))
        precondition(continuation.nodes[1]==manual,"future auto tangents do not overwrite manual handles")
        let heldNoDrag=PenCandidate(baseline:baseline,point:SIMD3(0.1,0.1,-0.35)).path()!
        precondition(heldNoDrag.nodes.last!.kind == .automatic)
        var closing=continuation
        precondition(closing.append(SIMD3(0.1,0.2,-0.35)))
        let closed=PenCandidate(baseline:closing,point:closing.nodes[0].position,closing:true).path()!
        precondition(closed.closed && closed.nodes.count==closing.nodes.count,"closure reuses first, no duplicate point")
        // Absolute screen XY and ray distance in portrait/landscape. No touch-down offset.
        for size in [SIMD2<Float>(375,812),SIMD2<Float>(812,375)] {
            let f:Float=1/tan(.pi/6),n:Float=0.01,z:Float=20
            let projection=simd_float4x4(SIMD4(f/(size.x/size.y),0,0,0),SIMD4(0,f,0,0),SIMD4(0,0,z/(n-z),-1),SIMD4(0,0,n*z/(n-z),0))
            let pixel=SIMD2<Float>(size.x*0.3,size.y*0.65)
            let ray=ScreenProjection.ray(screen:pixel,viewport:size,inverseProjection:simd_inverse(projection),inverseView:matrix_identity_float4x4)!
            let tip=ScreenDepthInput(camera:matrix_identity_float4x4,depth:0.35).tip(cameraPosition:.zero,rayOrigin:.zero,rayDirection:ray)!
            let clip=projection*SIMD4(tip.world,1),screen=SIMD2((clip.x/clip.w+1)*size.x/2,(1-clip.y/clip.w)*size.y/2)
            precondition(simd_distance(screen,pixel)<0.001 && abs(tip.cameraDistance-0.35)<0.00001)
            let anchor=tip.world
            let a=PenPlaneProjection.intersection(origin:.zero,ray:ray,point:anchor,normal:SIMD3(0,0,-1))!
            let ray2=ScreenProjection.ray(screen:pixel+SIMD2(35,-20),viewport:size,inverseProjection:simd_inverse(projection),inverseView:matrix_identity_float4x4)!
            let b=PenPlaneProjection.intersection(origin:.zero,ray:ray2,point:anchor,normal:SIMD3(0,0,-1))!
            precondition(abs((b-a).z)<0.00001 && b.x>a.x && b.y>a.y,"tangent direction/length, anchor fixed")
        }
        precondition(PenPlaneProjection.intersection(origin:.zero,ray:SIMD3(1,0,0),point:SIMD3(0,0,-1),normal:SIMD3(0,0,1))==nil)
        // Screen-overlap control priority is bounded and uses depth.
        var controls=BezierPath(color:draft.color)
        controls.nodes=[BezierNode(SIMD3(2,0,2)),BezierNode(SIMD3(1,0,1))]
        func project(_ p:SIMD3<Float>)->SIMD2<Float>? {p.z>0 ? SIMD2(p.x/p.z*100,p.y/p.z*100):nil}
        precondition(EditControlHit.find(path:controls,selected:nil,handles:true,screen:SIMD2(100,0),project:project,depth:{$0.z})?.node==1)
        controls.nodes=[BezierNode(SIMD3(0,0,1)),BezierNode(SIMD3(1,0,1))]
        controls.nodes[0].outgoing=SIMD3(0.3,0,1);controls.nodes[1].incoming=SIMD3(0.7,0,1)
        precondition(EditControlHit.find(path:controls,selected:nil,handles:true,screen:SIMD2(50,0),project:project,depth:{$0.z})==nil)
        let segment=CurveInteraction.hit(controls,screen:SIMD2(50,0),project:project,depth:{$0.z},tolerance:18)!
        precondition(segment.segment==0 && abs(segment.t-0.5)<0.001)
        let before=controls
        precondition(controls.insertAnchor(segment:segment.segment,t:segment.t) && controls.nodes.count==3)
        for i in 0...100 {let t=Float(i)/100;let actual=t<=segment.t ? CurveInteraction.point(controls.nodes[0],controls.nodes[1],t:t/segment.t):CurveInteraction.point(controls.nodes[1],controls.nodes[2],t:(t-segment.t)/(1-segment.t));precondition(simd_distance(actual,CurveInteraction.point(before.nodes[0],before.nodes[1],t:t))<0.00001)}
        // Complete three-direction lattice, shared world phase and explicit hard rejection.
        var grid=ReferenceGrid(camera:matrix_identity_float4x4,distance:0.35);grid.origin=SIMD3(0.2,-1,0.7);grid.yaw=0.4
        let pinnedGrid=grid
        for spacing:Float in [0.1,0.25,0.5,1] {
            let display=LatticeDisplay(extent:2,spacing:spacing),lines=try VolumeLattice.lines(reference:grid,display:display)
            precondition(lines.count==display.logicalLineCount*2 && lines.count<=LatticeDisplay.lineLimit*2)
            var directions=Set<Int>()
            for (a,b,_) in lines {
                let d=b-a,axis=(0..<3).max {abs(simd_dot(d,grid.axes[$0]))<abs(simd_dot(d,grid.axes[$1]))}!
                directions.insert(axis)
                for p in [a,b] {for axis in 0..<3 {let index=simd_dot(p-grid.origin,grid.axes[axis])/spacing;precondition(abs(index-index.rounded())<0.0001,"fixed integer world phase")}}
            }
            precondition(directions==Set([0,1,2]) && grid==pinnedGrid)
            precondition(simd_distance(grid.nearest(grid.origin+grid.axes[0]*0.11)!,grid.origin+grid.axes[0]*0.1)<0.00001)
        }
        precondition(!LatticeDisplay(extent:4,spacing:0.1).valid)
        do {_=try VolumeLattice.lines(reference:grid,display:LatticeDisplay(extent:32,spacing:0.1));preconditionFailure("reject before allocating over-budget geometry")} catch VolumeLattice.Failure.budget {}
        var right=AxisDragDecision();precondition(right.update(dx:-32,dy:0,rotation:true) == .shortcuts);precondition(right.update(dx:0,dy:100,rotation:true) == .shortcuts)
        var left=AxisDragDecision();precondition(left.update(dx:50,dy:0,rotation:true) == .undecided)
        for safe in [CGRect(x:8,y:40,width:304,height:500),CGRect(x:40,y:20,width:732,height:330)] {
            let row=CGRect(x:safe.minX,y:safe.maxY-60,width:safe.width,height:52),menu=CGSize(width:280,height:180)
            let offset=AngleMenuLayout.offset(row:row,menu:menu,safe:safe),rect=CGRect(x:row.midX-menu.width/2+offset.width,y:row.minY+offset.height,width:menu.width,height:menu.height)
            precondition(safe.contains(rect),"menu remains in real safe window")
        }
        var pinned=closed;pinned.positionPin=SIMD3(0.1,0.05,-0.35)
        let fixedPivot=pinned.positionPin!,ids:Set<UUID>=[pinned.id]
        precondition(!ObjectPositionPolicy.allows([pinned],ids:ids,kind:.move))
        precondition(ObjectPositionPolicy.allows([pinned],ids:ids,kind:.rotate))
        precondition(ObjectPositionPolicy.allows([pinned],ids:ids,kind:.scale))
        let other=BezierPath(color:draft.color)
        precondition(!ObjectPositionPolicy.allows([pinned,other],ids:[pinned.id,other.id],kind:.rotate),"group constraint intentionally unsupported")
        for kind:TransformKind in [.rotate,.scale] {
            let matrix=ObjectTransforms.matrix(pivot:fixedPivot,kind:kind,axis:SIMD3(0,1,0),value:kind == .rotate ? 90:2)
            precondition(simd_distance(ObjectTransforms.point(fixedPivot,matrix:matrix),fixedPivot)<0.000001)
            var changed=pinned;ObjectTransforms.apply(matrix,to:&changed,scale:kind == .scale ? 2:1)
            precondition(changed.positionPin==fixedPivot && changed.nodes != pinned.nodes)
        }
        print("PASS: center pen double/depth/handle FSM, projection, preview/commit identity, manual handle preservation, closure, point/segment depth priority, exact split, cubic-cell lattice/phase/budget/Snap, left-swipe lock and menu bounds (not actual touches)")
    }
}
