import Foundation
import CoreGraphics
import simd

enum AxisDragPhase:Equatable {case undecided,continuous,shortcuts}
struct AxisDragDecision {
    private(set) var phase:AxisDragPhase = .undecided
    mutating func update(dx:Double,dy:Double,rotation:Bool)->AxisDragPhase {
        if phase == .undecided {
            if rotation,dx < -28,abs(dx)>abs(dy)*1.2 {phase = .shortcuts}
            else if abs(dy)>=5 && (!rotation || abs(dy)>abs(dx)*1.1) {phase = .continuous}
        }
        return phase
    }
    static func value(dy:Double,kind:TransformKind)->Double {
        switch kind {case .rotate:return -dy*0.5;case .move:return -dy*0.002;case .scale:return min(20,max(0.05,exp(-dy*0.008)))}
    }
}
/// World Y is gravity. Near a vertical view, retain the last useful yaw.
struct HorizontalPlacement {
    private(set) var yaw:Float=0
    mutating func update(camera:simd_float4x4) {
        let f = -camera.columns.2.xyz,h=SIMD2(f.x,f.z)
        if f.isFiniteVector,simd_length(h)>0.2 {yaw=atan2(-f.x,-f.z)}
    }
    func frame(center:SIMD3<Float>,offset:Float=0)->ObjectFrame {
        let q=simd_quatf(angle:yaw+offset,axis:SIMD3(0,1,0))
        return ObjectFrame(center:center,u:q.act(SIMD3(1,0,0)),v:q.act(SIMD3(0,0,-1)))
    }
}

/// Place a transient menu inside the actual safe window, including narrow/landscape layouts.
enum AngleMenuLayout {
    static func offset(row:CGRect,menu:CGSize,safe:CGRect)->CGSize {
        let width=min(menu.width,safe.width),height=min(menu.height,safe.height)
        let x=min(max(row.minX-width-8,safe.minX),safe.maxX-width)
        let y=min(max(row.midY-height/2,safe.minY),safe.maxY-height)
        return CGSize(width:x-(row.midX-width/2),height:y-row.minY)
    }
}
