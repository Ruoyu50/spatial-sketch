import Foundation
import simd

struct CurveLocation:Equatable {
    var segment:Int,t:Float,world:SIMD3<Float>
}
enum CurveInteraction {
    static func point(_ a:BezierNode,_ b:BezierNode,t:Float)->SIMD3<Float> {
        let s:Float=1-t
        let p=a.position*(s*s*s)+a.outgoing*(3*s*s*t)
        let q=b.incoming*(3*s*t*t)+b.position*(t*t*t)
        return p+q
    }
    /// Bounded screen-space search on one selected object's actual cubics. Refine t,
    /// not the interpolated chord. Depth breaks near-overlap ties.
    static func hit(_ path:BezierPath,screen:SIMD2<Float>,project:(SIMD3<Float>)->SIMD2<Float>?,depth:(SIMD3<Float>)->Float,tolerance:Float=24)->CurveLocation? {
        let count=path.closed ? path.nodes.count:max(0,path.nodes.count-1)
        var hits:[(CurveLocation,Float,Float)]=[]
        for segment in 0..<count {
            let a=path.nodes[segment],b=path.nodes[(segment+1)%path.nodes.count]
            func distance(_ t:Float)->Float {project(point(a,b,t:t)).map {simd_distance($0,screen)} ?? .infinity}
            for j in 0..<64 {
                let l=Float(j)/64,r=Float(j+1)/64
                guard let p=project(point(a,b,t:l)),let q=project(point(a,b,t:r)) else {continue}
                let d=q-p,length=simd_length_squared(d)
                let f=length>0 ? min(1,max(0,simd_dot(screen-p,d)/length)):0
                guard simd_distance(screen,p+d*f)<=tolerance+2 else {continue}
                var lo=l,hi=r
                for _ in 0..<12 {let x=lo+(hi-lo)/3,y=hi-(hi-lo)/3;if distance(x)<distance(y) {hi=y}else {lo=x}}
                let t=(lo+hi)/2,world=point(a,b,t:t),error=distance(t),z=depth(world)
                guard t>0.002,t<0.998,error<=tolerance,z.isFinite,z>0 else {continue}
                hits.append((CurveLocation(segment:segment,t:t,world:world),error,z))
            }
        }
        guard let nearest=hits.map({$0.1}).min() else {return nil}
        return hits.filter {$0.1<=nearest+1}.min {a,b in abs(a.2-b.2)>0.001 ? a.2<b.2:a.1<b.1}?.0
    }
}

enum EditControlHit {
    /// Direct controls are resolved by screen distance before segment or Fill picking.
    /// Screen-coincident controls prefer the nearer valid depth; tolerances never grow.
    static func find(path:BezierPath,selected:PathSelection?,handles:Bool,screen:SIMD2<Float>,project:(SIMD3<Float>)->SIMD2<Float>?,depth:(SIMD3<Float>)->Float)->PathSelection? {
        func choose(_ candidates:[(PathSelection,Float,Float)])->PathSelection? {
            guard let nearest=candidates.map({$0.1}).min() else {return nil}
            return candidates.filter {$0.1<=nearest+1}.min {a,b in abs(a.2-b.2)>0.001 ? a.2<b.2:a.1<b.1}?.0
        }
        var hits:[(PathSelection,Float,Float)]=[]
        if handles,let selected,selected.pathID==path.id,path.nodes.indices.contains(selected.node) {
            let node=path.nodes[selected.node]
            if let anchor=project(node.position) {
                for (part,point) in [(ControlPart.incoming,node.incoming),(.outgoing,node.outgoing)] {
                    if let p=project(point),simd_distance(p,anchor)>=6,simd_distance(p,screen)<=16,depth(point)>0 {
                        hits.append((PathSelection(pathID:path.id,node:selected.node,part:part),simd_distance(p,screen),depth(point)))
                    }
                }
            }
        }
        for (i,node) in path.nodes.enumerated() {
            if let p=project(node.position),simd_distance(p,screen)<=18,depth(node.position)>0 {
                hits.append((PathSelection(pathID:path.id,node:i,part:.anchor),simd_distance(p,screen),depth(node.position)))
            }
        }
        return choose(hits)
    }
}
