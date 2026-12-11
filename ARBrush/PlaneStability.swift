import Foundation
import simd

enum PlaneKind {case floor,wall,unknown,other}
struct PlaneSample {
    var id:UUID,center:SIMD3<Float>,normal:SIMD3<Float>,area:Float,kind:PlaneKind,horizontal:Bool
}
struct PlaneStability {
    struct Track {var sample:PlaneSample,first:Double,last:Double,count:Int}
    private(set) var tracks:[UUID:Track]=[:]
    mutating func observe(_ input:[PlaneSample],time:Double) {
        tracks=tracks.filter {time-$0.value.last<3}
        for sample in input.filter({$0.center.isFiniteVector && $0.normal.isFiniteVector && $0.area>=0.25}).sorted(by:{$0.area>$1.area}).prefix(64) {
            if var old=tracks[sample.id] {
                let cosine=abs(simd_dot(old.sample.normal,sample.normal)),offset=abs(simd_dot(sample.center-old.sample.center,old.sample.normal))
                if cosine<0.9986 || offset>0.025 {old.first=time;old.count=0}
                old.sample=sample;old.last=time;old.count+=1;tracks[sample.id]=old
            } else {tracks[sample.id]=Track(sample:sample,first:time,last:time,count:1)}
        }
        if tracks.count>64 {tracks=Dictionary(uniqueKeysWithValues:tracks.values.sorted {$0.last>$1.last}.prefix(64).map {($0.sample.id,$0)})}
    }
    var stable:[PlaneSample] {tracks.values.filter {$0.count>=6 && $0.last-$0.first>=1.5}.map(\.sample)}
    func ground(below height:Float)->PlaneSample? {
        let valid=stable.filter {$0.horizontal && abs($0.normal.y)>0.98 && $0.center.y<height-0.1 && ($0.kind == .floor || $0.kind == .unknown)}
        let floors=valid.filter {$0.kind == .floor}
        return (floors.isEmpty ? valid:floors).min {$0.center.y<$1.center.y}
    }
    func wallYaw(near reference:Float)->Float? {
        guard let wall=stable.filter({$0.kind == .wall && !$0.horizontal && abs($0.normal.y)<0.15 && $0.area>=0.5}).max(by:{$0.area<$1.area}) else {return nil}
        let n=SIMD3<Float>(wall.normal.x,0,wall.normal.z),t=simd_normalize(simd_cross(SIMD3<Float>(0,1,0),n)),yaw=atan2(-t.x,-t.z)
        let candidates=(-4...4).map {yaw+Float($0)*Float.pi/2}
        return candidates.min {abs($0-reference)<abs($1-reference)}
    }
}
enum CalibrationStep {case floor,heading}
