import Foundation
import Combine
import simd

private final class BoundedOldObserverProbe:ObservableObject {
    var calls=0
    @Published var opacity:Double=0.4 {didSet {calls+=1;if calls<8 {opacity=min(1,max(0,opacity))}}}
}
@main struct AxisCalibrationChecks {
    static func main() throws {
        let probe=BoundedOldObserverProbe();probe.opacity=0.8
        precondition(probe.calls==8,"old Published self-write reenters; deliberately bounded, not a crash test")
        precondition(ReferenceAppearance.normalized(.nan)==0.8 && ReferenceAppearance.normalized(-2)==0 && ReferenceAppearance.normalized(2)==1)
        let suite="ARBrush.OpacityMigration.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        defaults.set(0.4,forKey:ReferenceAppearance.opacityKey)
        precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==0.8,"unversioned old default migrated")
        defaults.set(0.4,forKey:ReferenceAppearance.opacityKey)
        precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==0.4,"subsequent explicit 40% survives")
        defaults.set(0.17,forKey:ReferenceAppearance.opacityKey);defaults.removeObject(forKey:ReferenceAppearance.migrationKey)
        precondition(ReferenceAppearance.loadOpacity(defaults:defaults)==0.17,"other old custom choices retained")
        var vertical=AxisDragDecision()
        precondition(vertical.update(dx:0,dy:0,rotation:true) == .undecided)
        precondition(vertical.update(dx:1,dy:-8,rotation:true) == .continuous)
        precondition(vertical.update(dx:100,dy:-9,rotation:true) == .continuous,"direction lock prevents oscillation")
        var right=AxisDragDecision()
        precondition(right.update(dx:-35,dy:1,rotation:true) == .shortcuts)
        precondition(right.update(dx:-1,dy:100,rotation:true) == .shortcuts)
        precondition(AxisDragDecision.value(dy:0,kind:.rotate)==0 && AxisDragDecision.value(dy:-20,kind:.rotate)==10)
        precondition(abs(AxisDragDecision.value(dy:-50,kind:.move)-0.1)<0.000001)
        precondition(AxisDragDecision.value(dy:0,kind:.scale)==1 && AxisDragDecision.value(dy:1e6,kind:.scale)==0.05)
        // Each shortcut is an increment composed from its gesture start, not accumulated preview frames.
        let frame=ObjectFrame(center:.zero,u:SIMD3(1,0,0),v:SIMD3(0,0,-1))
        var p=BezierPath(color:SIMD4(1,0,0,1));p.preset=PresetDefinition(frame:frame);p.rebuildPreset()
        let original=p,m=ObjectTransforms.matrix(pivot:.zero,kind:.rotate,axis:SIMD3(0,1,0),value:30)
        for _ in 0..<100 {p=original;ObjectTransforms.apply(m,to:&p)}
        precondition(simd_distance(p.preset!.frame.u,SIMD3(cos(Float.pi/6),0,-sin(Float.pi/6)))<0.00001)
        var heading=HorizontalPlacement()
        let yaw:Float=0.7
        let rotation=simd_float4x4(simd_quatf(angle:yaw,axis:SIMD3(0,1,0))*simd_quatf(angle:0.8,axis:SIMD3(1,0,0))*simd_quatf(angle:0.4,axis:SIMD3(0,0,1)))
        heading.update(camera:rotation)
        let horizontal=heading.frame(center:SIMD3(1,2,3),offset:0.3)
        precondition(abs(horizontal.normal.y-1)<0.00001 && abs(horizontal.u.y)<0.00001 && abs(horizontal.v.y)<0.00001)
        let old=heading.yaw
        heading.update(camera:simd_float4x4(simd_quatf(angle:Float.pi/2,axis:SIMD3(1,0,0))))
        precondition(heading.yaw==old,"vertical view retains last heading")
        var observations=PlaneStability()
        let floor=PlaneSample(id:UUID(),center:SIMD3(0,-1,0),normal:SIMD3(0,1,0),area:2,kind:.floor,horizontal:true)
        let wall=PlaneSample(id:UUID(),center:SIMD3(0,0,-2),normal:SIMD3(0,0,1),area:2,kind:.wall,horizontal:false)
        observations.observe([floor,wall],time:0);precondition(observations.ground(below:0)==nil)
        for i in 1...8 {observations.observe([floor,wall],time:Double(i)*0.25)}
        precondition(observations.ground(below:0)?.id==floor.id && observations.wallYaw(near:0) != nil)
        var jitter=floor;jitter.center.y += 0.1;observations.observe([jitter,wall],time:2.25)
        precondition(observations.ground(below:0)==nil,"unstable offset resets confidence")
        var furniture=wall;furniture.kind = .other
        observations.observe([furniture],time:6)
        precondition(observations.wallYaw(near:0)==nil,"expired wall and non-wall furniture do not provide room heading")
        print("PASS: bounded Published recursion repro, opacity normalization/migration, drag direction locking/units, incremental rotation, gravity-horizontal yaw/vertical-view hold, stable plane filtering (not actual touches or optical alpha)")
    }
}
