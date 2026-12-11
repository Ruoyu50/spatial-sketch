import Foundation
import CoreGraphics
import simd

/// One canvas state machine owns tap pairing, depth and the captured second contact.
enum CenterPenPhase:Equatable {case idle,depth,captured,handles,cancelled}
struct CenterPenGesture {
    static let doubleInterval=0.32,holdDuration=0.30
    private(set) var phase:CenterPenPhase = .idle
    private var lastTap:(Double,SIMD2<Float>)?
    private var start=SIMD2<Float>.zero
    private var began:Double=0
    private var depthAtStart:Float=0.35
    private var travel:Float=0
    mutating func down(time:Double,point:SIMD2<Float>,depth:Float)->Bool {
        let second=lastTap.map {time-$0.0>=0 && time-$0.0<=Self.doubleInterval && simd_distance(point,$0.1)<=44} ?? false
        lastTap=nil;start=point;began=time;depthAtStart=depth;travel=0
        phase=second ? .captured:.depth
        return second
    }
    mutating func move(time:Double,point:SIMD2<Float>)->Float? {
        travel=max(travel,simd_distance(start,point))
        if phase == .depth {return min(8,max(0.10,depthAtStart-(point.y-start.y)*0.002))}
        if phase == .captured {
            if time-began>=Self.holdDuration {phase = .handles}
            else if travel>10 {phase = .cancelled}
        }
        return nil
    }
    mutating func up(time:Double,point:SIMD2<Float>)->Bool {
        _ = move(time:time,point:point)
        let commit=phase == .captured || phase == .handles
        if phase == .depth,time-began<0.25,travel<=6 {lastTap=(time,point)}
        phase = .idle
        return commit
    }
    mutating func cancel() {phase = .idle;lastTap=nil}
}
/// HUD rectangles are measured in ARView coordinates, never from a screen-size constant.
enum UsableCanvas {
    static func rect(bounds:CGRect,top:CGRect?,bottom:CGRect?,rail:CGRect?)->CGRect {
        var result=bounds
        if let top,!top.isEmpty {let y=max(result.minY,min(result.maxY,top.maxY));result.size.height=max(0,result.maxY-y);result.origin.y=y}
        if let bottom,!bottom.isEmpty {result.size.height=max(0,min(result.maxY,bottom.minY)-result.minY)}
        if let rail,!rail.isEmpty {result.size.width=max(0,min(result.maxX,rail.minX)-result.minX)}
        return result.width>1 && result.height>1 ? result:bounds
    }
}
struct PenCandidate {
    var baseline:BezierPath
    var point:SIMD3<Float>
    var closing=false
    var tangent:SIMD3<Float>?
    func path()->BezierPath? {
        guard point.isFiniteVector,tangent?.isFiniteVector ?? true else {return nil}
        var result=baseline
        if closing {
            guard result.nodes.count>=3 else {return nil}
            if let tangent {Self.manual(&result.nodes[0],tangent:tangent)}
            guard result.close() else {return nil}
        } else {
            guard result.append(point) else {return nil}
            if let tangent {Self.manual(&result.nodes[result.nodes.count-1],tangent:tangent)}
        }
        return result
    }
    private static func manual(_ node:inout BezierNode,tangent:SIMD3<Float>) {
        node.kind = .manual;node.incoming=node.position-tangent;node.outgoing=node.position+tangent
        node.incomingEdited=true;node.outgoingEdited=true
    }
}
enum PenPlaneProjection {
    static func intersection(origin:SIMD3<Float>,ray:SIMD3<Float>,point:SIMD3<Float>,normal:SIMD3<Float>)->SIMD3<Float>? {
        let denominator=simd_dot(ray,normal)
        guard denominator.isFinite,abs(denominator)>0.0001 else {return nil}
        let t=simd_dot(point-origin,normal)/denominator
        guard t.isFinite,t>=0.1,t<=8 else {return nil}
        let result=origin+ray*t
        return result.isFiniteVector ? result:nil
    }
}

/// Ray distance, not camera-forward z and not a second accumulated phone displacement.
enum CenterPenProjection {
    static func point(origin:SIMD3<Float>,ray:SIMD3<Float>,distance:Float)->SIMD3<Float>? {
        guard origin.isFiniteVector,ray.isFiniteVector,distance.isFinite,(0.10...8).contains(distance),simd_length(ray)>0.0001 else {return nil}
        let point=origin+simd_normalize(ray)*distance
        return point.isFiniteVector ? point:nil
    }
}
