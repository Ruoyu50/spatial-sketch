import Foundation
import simd

/// Finite display reference only. It never projects/locks the user's path to a plane.
struct ReferenceGrid: Equatable {
    var origin: SIMD3<Float>
    var yaw: Float = 0
    var halfExtent: Float = 2
    let spacing: Float = 0.1
    var axes:[SIMD3<Float>] {
        let rotation=simd_quatf(angle:yaw,axis:SIMD3(0,1,0))
        return [rotation.act(SIMD3(1,0,0)),SIMD3(0,1,0),rotation.act(SIMD3(0,0,1))]
    }
    init(camera:simd_float4x4,distance:Float) {
        origin=camera.columns.3.xyz-camera.columns.2.xyz*max(0.6,distance)
    }
    func adjusted(height:Double,yawDegrees:Double)->ReferenceGrid? {
        guard height.isFinite,abs(height)<=50,yawDegrees.isFinite,abs(yawDegrees)<=360 else {return nil}
        var copy=self
        copy.origin.y=Float(height)
        copy.yaw=Float(yawDegrees * .pi / 180)
        return copy
    }

    func world(_ x:Float,_ y:Float,_ z:Float=0)->SIMD3<Float> {origin+axes[0]*x+axes[1]*y+axes[2]*z}
    func nearest(_ point:SIMD3<Float>)->SIMD3<Float>? {
        let delta=point-origin,basis=axes
        let local=SIMD3(simd_dot(delta,basis[0]),simd_dot(delta,basis[1]),simd_dot(delta,basis[2]))
        let snapped=SIMD3((local.x/spacing).rounded(),(local.y/spacing).rounded(),(local.z/spacing).rounded())*spacing
        guard abs(snapped.x)<=halfExtent+0.00001,abs(snapped.y)<=halfExtent+0.00001,abs(snapped.z)<=halfExtent+0.00001 else {return nil}
        return world(snapped.x,snapped.y,snapped.z)
    }
    var mainSpacing:Float {halfExtent<=2 ? 0.5:halfExtent<=4 ? 1:halfExtent<=8 ? 2:4}
    var referenceHeight:Float {min(4,halfExtent*2)}
    func heightLines()->[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)] {
        var result:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)]=[]
        for x in [-halfExtent,halfExtent] {for z in [-halfExtent,halfExtent] {
            result.append((world(x,0,z),world(x,referenceHeight,z),axes[0]))
        }}
        for i in 1...max(1,Int(referenceHeight/0.5)) {
            let y=Float(i)*0.5
            // Two far-side height references, no below-floor cage.
            result.append((world(-halfExtent,y,-halfExtent),world(halfExtent,y,-halfExtent),axes[1]))
            result.append((world(-halfExtent,y,-halfExtent),world(-halfExtent,y,halfExtent),axes[1]))
        }
        return result
    }
    func latticeLines(dense:Bool=false)->[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)] {
        var lines:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)]=[]
        let step=mainSpacing,n=Int((halfExtent/step).rounded())
        func add(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ normal:SIMD3<Float>) {
            lines.append((a,b,normal))
        }
        for i in -n...n {
            let x=Float(i)*step
            add(world(x,0,-halfExtent),world(x,0,halfExtent),axes[1])
            add(world(-halfExtent,0,x),world(halfExtent,0,x),axes[1])
        }
        if dense {
            for i in -n...n {for j in -n...n {
                add(world(Float(i)*step,0,Float(j)*step),world(Float(i)*step,referenceHeight,Float(j)*step),axes[0])
            }}
            for level in 1...max(1,Int(referenceHeight/step)) {for i in -n...n {
                let y=min(referenceHeight,Float(level)*step),x=Float(i)*step
                add(world(x,y,-halfExtent),world(x,y,halfExtent),axes[1])
                add(world(-halfExtent,y,x),world(halfExtent,y,x),axes[1])
            }}
        }
        lines += heightLines()
        return lines
    }
    func floorLines()->[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)] {
        var result:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)]=[]
        let range=min(2,halfExtent),steps=Int((range/spacing).rounded())
        for i in -steps...steps {
            let t=Float(i)*spacing
            result.append((world(t,0,-range),world(t,0,range),SIMD3(0,1,0)))
            result.append((world(-range,0,t),world(range,0,t),SIMD3(0,1,0)))
        }
        return result
    }
}
struct SnapTarget: Equatable { var pathID: UUID?; var node: Int; var point: SIMD3<Float>; var closure: Bool }
/// Hysteresis state is shared by real sampling and unit tests; tolerances are UIKit points.
struct SnapState {
    var target: SnapTarget?
    mutating func choose(_ candidates: [(SnapTarget, Float, Float)], enabled: Bool) -> SnapTarget? {
        guard enabled else {target=nil;return nil}
        if target?.closure != true,let closure=candidates.filter({$0.0.closure && $0.1<=18 && $0.2<=0.08}).min(by:{$0.1<$1.1}) {
            target=closure.0;return target
        }
        if let previous=target,let held=candidates.first(where: {
            $0.0.pathID==previous.pathID && $0.0.node==previous.node && (previous.pathID != nil || $0.0.point==previous.point)
        }),held.1<=26,held.2<=0.12 {
            target=held.0;return target
        }
        let best=candidates.filter {$0.1<=18 && $0.2<=0.08}.min {a,b in
            if a.0.closure != b.0.closure {return a.0.closure}
            return a.1<b.1
        }
        target=best?.0;return target
    }
}

/// One appearance preference shared by camera and studio guides. Snap is independent.
enum ReferenceAppearance {
    static let opacityKey="ARBrush.referenceGridOpacity"
    static let migrationKey="ARBrush.referenceGridOpacity.version"
    static func normalized(_ value:Double)->Double {value.isFinite ? min(1,max(0,value)):0.8}
    static func loadOpacity(defaults:UserDefaults = .standard)->Double {
        let stored=(defaults.object(forKey:opacityKey) as? NSNumber)?.doubleValue
        var value:Double
        if let stored {value=normalized(stored)}else {value=0.8}
        if defaults.integer(forKey:migrationKey)<1 {
            // Previous unversioned 40% default cannot be distinguished from an explicit 40%.
            // Migrate it once; any later user choice, including 40%, is retained.
            if stored==nil || stored.map({abs($0-0.4)<0.000001})==true {value=0.8}
            defaults.set(value,forKey:opacityKey);defaults.set(1,forKey:migrationKey)
        }
        return value
    }
}
