import Foundation
import CoreGraphics
import simd

struct ScreenGizmo {
    var axis:TransformAxis,kind:TransformKind
    var points:[CGPoint]
    var center:CGPoint
    var pixelsPerMeter:Float
    func nearest(_ p:CGPoint)->(distance:CGFloat,phase:Float) {
        var best:CGFloat = .infinity,phase:Float=0
        for i in 1..<points.count {
            let a=points[i-1],b=points[i],dx=b.x-a.x,dy=b.y-a.y,l=dx*dx+dy*dy
            let t=l>0 ? min(1,max(0,((p.x-a.x)*dx+(p.y-a.y)*dy)/l)):0,d=hypot(p.x-a.x-t*dx,p.y-a.y-t*dy)
            if d<best {best=d;phase=(Float(i-1)+Float(t))/Float(points.count-1)*2*Float.pi}
        }
        return (best,phase)
    }
    func movement(_ p:CGPoint,from start:CGPoint)->Float {
        guard let end=points.last,let begin=points.first else {return 0}
        let d=SIMD2<Float>(Float(end.x-begin.x),Float(end.y-begin.y))
        return simd_dot(SIMD2(Float(p.x-start.x),Float(p.y-start.y)),simd_normalize(d))/max(1,pixelsPerMeter)
    }
}
enum GizmoGeometry {
    static func make(pivot:SIMD3<Float>,basis:simd_float3x3,kind:TransformKind,cameraRight:SIMD3<Float>,project:(SIMD3<Float>)->CGPoint?)->[ScreenGizmo] {
        guard kind != .scale,let center=project(pivot) else {return []}
        let size=project(pivot+cameraRight*0.1).map {hypot($0.x-center.x,$0.y-center.y)} ?? 40
        let radius=min(1.5,max(0.02,0.1*54/Float(max(1,size))))
        var result:[ScreenGizmo]=[]
        for (i,axis) in [TransformAxis.x,.y,.z].enumerated() {
            if kind == .move {
                guard let p=project(pivot+basis[i]*0.1) else {continue}
                let length=hypot(p.x-center.x,p.y-center.y);guard length>2 else {continue}
                let end=CGPoint(x:center.x+(p.x-center.x)*64/length,y:center.y+(p.y-center.y)*64/length)
                result.append(ScreenGizmo(axis:axis,kind:kind,points:[center,end],center:center,pixelsPerMeter:Float(length)*10))
            } else {
                let points=(0...72).compactMap {j -> CGPoint? in let angle=Float(j)/72*2*Float.pi;return project(pivot+(basis[(i+1)%3]*cos(angle)+basis[(i+2)%3]*sin(angle))*radius)}
                guard points.count==73 else {continue}
                var area:CGFloat=0,maxRadius:CGFloat=0
                for j in 1..<points.count {let a=points[j-1],b=points[j];area+=(a.x-center.x)*(b.y-center.y)-(a.y-center.y)*(b.x-center.x);maxRadius=max(maxRadius,hypot(a.x-center.x,a.y-center.y))}
                guard abs(area)>maxRadius*maxRadius*0.25 else {continue} // Edge-on: use the axis buttons.
                result.append(ScreenGizmo(axis:axis,kind:kind,points:points,center:center,pixelsPerMeter:0))
            }
        }
        return result
    }
    static func hit(_ paths:[ScreenGizmo],point:CGPoint)->ScreenGizmo? {
        paths.filter {$0.kind != .move || hypot(point.x-$0.center.x,point.y-$0.center.y)>22}.map {($0,$0.nearest(point).distance)}.filter {$0.1<=16}.min {$0.1<$1.1}?.0
    }
    static func angleDelta(_ a:Float,_ b:Float)->Float {var d=b-a;while d>Float.pi {d-=2*Float.pi};while d < -Float.pi {d+=2*Float.pi};return d}
}
