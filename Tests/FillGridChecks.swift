import Foundation
import simd

@main struct FillGridChecks {
    static func main() throws {
        var fixed=ReferenceGrid(camera:matrix_identity_float4x4,distance:4)
        fixed.origin=SIMD3(3,-1.2,-7);fixed.yaw=0.61
        let before=fixed,snap=fixed.nearest(fixed.world(0.11,0.19,-0.21))!
        for size:Float in [2,4,8,16,32] {
            for step:Float in [0.1,0.25,0.5,1] {
                var display=LatticeDisplay(extent:size,spacing:step)
                let camera=fixed.world(13.2,1.5,-5.7)
                display.moveNear(camera,reference:fixed)
                precondition(display.contains(camera,reference:fixed),"even the2 m window must contain the user after relocation")
                let shifted=display.reference(from:fixed)
                precondition(shifted.yaw==fixed.yaw && shifted.origin.y==fixed.origin.y && fixed==before)
                precondition(fixed.nearest(fixed.world(0.11,0.19,-0.21))==snap,"Snap stays on its original domain")
                if display.valid {
                    let lines=try VolumeLattice.lines(reference:fixed,display:display)
                    precondition(lines.count==display.logicalLineCount*2 && lines.count<=LatticeDisplay.lineLimit*2)
                    for (a,b,_) in lines {for p in [a,b] {for axis in 0..<3 {
                        let index=simd_dot(p-fixed.origin,fixed.axes[axis])/step
                        precondition(abs(index-index.rounded())<0.0002,"phase fixed at calibrated origin, no sliding")
                    }}}
                } else {do {_=try VolumeLattice.lines(reference:fixed,display:display);preconditionFailure("over-budget rejected")}catch VolumeLattice.Failure.budget {}}
                for (a,b,_) in shifted.latticeLines() {for p in [a,b] {
                    let d=p-fixed.origin
                    for axis in [0,2] {let i=simd_dot(d,fixed.axes[axis])/shifted.mainSpacing;precondition(abs(i-i.rounded())<0.0002)}
                }}
            }
        }
        var rectangle=BezierPath(color:SIMD4(1,0,0,1))
        rectangle.preset=PresetDefinition(kind:.rectangle,frame:ObjectFrame(center:.zero,u:SIMD3(1,0,0),v:SIMD3(0,1,0)))
        rectangle.rebuildPreset()
        precondition(ExtrusionEligibility.reason(path:rectangle,selectionCount:1,validFill:true)==nil)
        precondition(ExtrusionEligibility.reason(path:rectangle,selectionCount:2,validFill:true) != nil)
        var open=rectangle;open.closed=false
        precondition(ExtrusionEligibility.reason(path:open,selectionCount:1,validFill:true)=="开放路径不能平面挤出，请先闭合路径")
        var hidden=rectangle;hidden.fill.enabled=false
        precondition(ExtrusionEligibility.reason(path:hidden,selectionCount:1,validFill:true)=="请先开启 Fill，再挤出轮廓")
        var bent=rectangle;bent.preset=nil;bent.nodes[0].position.z=0.06;bent.nodes[0].incoming=bent.nodes[0].position;bent.nodes[0].outgoing=bent.nodes[0].position
        precondition(ExtrusionEligibility.reason(path:bent,selectionCount:1,validFill:true)==ModelingFailure.planar.rawValue)
        precondition(ExtrusionEligibility.reason(path:rectangle,selectionCount:1,validFill:false)=="当前 Fill 无效，请调整轮廓后重试")
        let source=rectangle
        for h:Float in [-0.2,0.2] {
            var p=rectangle;p.construction = .extrusion(h)
            let solid=try ModelingGeometry.generate(p)
            precondition(solid.geometry.indices.count>0 && solid.geometry.vertices.allSatisfy(\.isFiniteVector))
            precondition(rectangle==source)
        }
        var concave=BezierPath(color:rectangle.color)
        concave.nodes=[SIMD3<Float>(0,0,0),SIMD3(0.4,0,0),SIMD3(0.4,0.4,0),SIMD3(0.2,0.15,0),SIMD3(0,0.4,0)].map {var n=BezierNode($0);n.kind = .corner;return n};concave.closed=true;concave.finished=true
        precondition(ExtrusionEligibility.reason(path:concave,selectionCount:1,validFill:true)==nil)
        for h:Float in [-0.3,0.3] {var solid=concave;solid.construction = .extrusion(h);let g=try ModelingGeometry.generate(solid).geometry;precondition(g.indices.count%3==0 && g.vertices.allSatisfy(\.isFiniteVector))}
        let patch=try FillGeometry.generate(BezierTessellation.points(bent))
        let point=(patch.vertices[Int(patch.indices[0])]+patch.vertices[Int(patch.indices[1])]+patch.vertices[Int(patch.indices[2])])/3
        let n=simd_normalize(simd_cross(patch.vertices[Int(patch.indices[1])]-patch.vertices[Int(patch.indices[0])],patch.vertices[Int(patch.indices[2])]-patch.vertices[Int(patch.indices[0])]))
        precondition(FillGeometry.rayHit(patch,origin:point+n,direction:-n) != nil)
        precondition(FillGeometry.rayHit(patch,origin:point-n,direction:n) != nil,"front/back hit the same canonical region, no duplicate selection mesh")
        precondition(patch.vertices.count<=4096 && patch.indices.count/3<=6144)
        print("PASS: window relocation/phase/budgets/Snap identity at every extent/spacing, extrusion preflight and +/- rectangle, canonical two-sided nonplanar Fill hits (not actual touches)")
    }
}
