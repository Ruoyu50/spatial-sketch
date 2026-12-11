import Foundation
import simd

struct LatticeDisplay:Equatable {
    var extent:Float=4
    var spacing:Float=0.5
    var center=SIMD2<Float>.zero // Local X/Z display offset, never a calibration/Snap origin.
    var windowStep:Float {extent<=8 ? 1:extent<=16 ? 2:4} // Integer multiple of all cell and current main spacings.
    mutating func moveNear(_ camera:SIMD3<Float>,reference:ReferenceGrid) {
        guard camera.isFiniteVector else {return}
        let delta=camera-reference.origin,a=reference.axes
        let next=SIMD2((simd_dot(delta,a[0])/windowStep).rounded(),(simd_dot(delta,a[2])/windowStep).rounded())*windowStep
        guard next.x.isFinite,next.y.isFinite,abs(next.x)<=10000,abs(next.y)<=10000 else {return}
        center=next
    }
    func reference(from fixed:ReferenceGrid)->ReferenceGrid {
        let offset=SIMD2((center.x/windowStep).rounded(),(center.y/windowStep).rounded())*windowStep
        var result=fixed;result.origin=fixed.world(offset.x,0,offset.y);result.halfExtent=extent/2;return result
    }
    func contains(_ camera:SIMD3<Float>,reference:ReferenceGrid)->Bool {
        let r=self.reference(from:reference),d=camera-r.origin,a=r.axes
        return abs(simd_dot(d,a[0]))<=extent/2 && abs(simd_dot(d,a[2]))<=extent/2
    }
    var height:Float {min(4,extent)}
    static let lineLimit=1800
    var logicalLineCount:Int {
        guard extent.isFinite,spacing.isFinite,(2...32).contains(extent),(0.1...1).contains(spacing) else {return Int.max}
        let x=Int((extent/spacing).rounded())+1,y=Int((height/spacing).rounded())+1
        return 2*x*y+x*x
    }
    var parametersValid:Bool {center.x.isFinite && center.y.isFinite && [Float(2),4,8,16,32].contains(extent) && [Float(0.1),0.25,0.5,1].contains(spacing)}
    var valid:Bool {parametersValid && logicalLineCount<=Self.lineLimit}
}
enum VolumeLattice {
    typealias Line=(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)
    enum Failure:Error {case budget}
    static func lines(reference:ReferenceGrid,display:LatticeDisplay)throws->[Line] {
        guard display.valid else {throw Failure.budget}
        let reference=display.reference(from:reference)
        let n=Int((display.extent/2/display.spacing).rounded()),ny=Int((display.height/display.spacing).rounded()),step=display.spacing,axes=reference.axes
        var lines:[Line]=[];lines.reserveCapacity(display.logicalLineCount*2)
        func add(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ axis:Int) {
            lines.append((a,b,axes[(axis+1)%3]));lines.append((a,b,axes[(axis+2)%3]))
        }
        let h=Float(n)*step,height=Float(ny)*step
        for y in 0...ny {for z in -n...n {add(reference.world(-h,Float(y)*step,Float(z)*step),reference.world(h,Float(y)*step,Float(z)*step),0)}}
        for x in -n...n {for z in -n...n {add(reference.world(Float(x)*step,0,Float(z)*step),reference.world(Float(x)*step,height,Float(z)*step),1)}}
        for y in 0...ny {for x in -n...n {add(reference.world(Float(x)*step,Float(y)*step,-h),reference.world(Float(x)*step,Float(y)*step,h),2)}}
        return lines
    }
}
