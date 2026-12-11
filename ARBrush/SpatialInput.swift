import Foundation
import simd

/// Screen-relative XY, signed net camera translation for world depth. No gain or smoothing.
struct ScreenDepthInput {
    static let cameraDistanceRange: ClosedRange<Float> = 0.10...8
    let origin: SIMD3<Float>
    let forward: SIMD3<Float>
    let initialDepth: Float

    init(camera: simd_float4x4, depth: Float) {
        origin = camera.columns.3.xyz
        forward = -camera.columns.2.xyz
        initialDepth = depth
    }
    func displacement(_ cameraPosition: SIMD3<Float>) -> Float {
        simd_dot(cameraPosition - origin, forward)
    }
    func inputDepth(_ cameraPosition: SIMD3<Float>) -> Float {
        initialDepth + displacement(cameraPosition)
    }
    struct Tip {
        let world: SIMD3<Float>
        /// Nominal signed input coordinate; after rotation this is not a fixed world-axis projection.
        let depth: Float
        let cameraDistance: Float
    }
    func tip(cameraPosition: SIMD3<Float>, rayOrigin: SIMD3<Float>, rayDirection: SIMD3<Float>) -> Tip? {
        guard cameraPosition.isFiniteVector, rayOrigin.isFiniteVector, rayDirection.isFiniteVector,
              simd_length_squared(rayDirection) > 0.0001 else { return nil }
        let depth = inputDepth(cameraPosition)
        let ray = simd_normalize(rayDirection)
        // Co-moving screen ray: signed depth travel is already in the current camera origin.
        // Adding displacement again to ray travel would count forward motion twice.
        guard depth.isFinite, initialDepth.isFinite else { return nil }
        let safeDistance = min(Self.cameraDistanceRange.upperBound, max(Self.cameraDistanceRange.lowerBound, initialDepth))
        let world = rayOrigin + ray * safeDistance
        let distance = simd_distance(world, cameraPosition)
        guard world.isFiniteVector, distance >= Self.cameraDistanceRange.lowerBound - 0.00001 && distance <= Self.cameraDistanceRange.upperBound + 0.00001 else { return nil }
        return Tip(world: world, depth: depth, cameraDistance: distance)
    }
    static func screenTarget(center: SIMD2<Float>, start: SIMD2<Float>, current: SIMD2<Float>) -> SIMD2<Float> {
        center + current - start
    }
}

/// Invert ARKit's orientation-aware projection/view matrices in the actual ARView viewport.
/// UIKit points have top-left origin; clip coordinates have bottom-left origin.
enum ScreenProjection {
    static func ray(screen: SIMD2<Float>, viewport: SIMD2<Float>, inverseProjection: simd_float4x4, inverseView: simd_float4x4) -> SIMD3<Float>? {
        guard viewport.x > 0, viewport.y > 0 else { return nil }
        let clip = SIMD4<Float>(2 * screen.x / viewport.x - 1, 1 - 2 * screen.y / viewport.y, 0.5, 1)
        let homogeneous = inverseProjection * clip
        guard abs(homogeneous.w) > 0.000001 else { return nil }
        // Rotate the view ray as a vector, avoiding precision loss from subtracting two world positions.
        let delta = (inverseView * SIMD4<Float>(homogeneous.xyz / homogeneous.w, 0)).xyz
        guard delta.isFiniteVector, simd_length_squared(delta) > 0.000001 else { return nil }
        return simd_normalize(delta)
    }
}

enum RawTracking {
    static func usable(_ position: SIMD3<Float>, after previous: SIMD3<Float>?) -> Bool {
        position.isFiniteVector && (previous.map { simd_distance($0, position) <= 0.25 } ?? true)
    }
}
extension SIMD4 where Scalar == Float { var xyz: SIMD3<Float> { SIMD3(x, y, z) } }
extension SIMD3 where Scalar == Float { var isFiniteVector: Bool { x.isFinite && y.isFinite && z.isFinite } }

/// A live center-ray target with a screen-plane offset for the same frame.
struct BrushTipInput {
    let center: SIMD3<Float>
    let right: SIMD3<Float>
    let up: SIMD3<Float>
    let metersPerPoint: SIMD2<Float>

    func point(offset:SIMD2<Float>)->SIMD3<Float> {
        center + right * (offset.x * metersPerPoint.x) - up * (offset.y * metersPerPoint.y)
    }

    /// Derive both pixel axes from the inverse projection (including interface orientation).
    static func screenPlane(depth:Float,viewport:SIMD2<Float>,inverseProjection:simd_float4x4,
                            viewToWorld:simd_float4x4)->(right:SIMD3<Float>,up:SIMD3<Float>,scale:SIMD2<Float>)? {
        let center=viewport/2
        func planePoint(_ screen:SIMD2<Float>)->SIMD3<Float>? {
            guard let ray=ScreenProjection.ray(screen:screen,viewport:viewport,
                                               inverseProjection:inverseProjection,inverseView:matrix_identity_float4x4),
                  ray.z < -0.00001 else {return nil}
            return ray * (-depth/ray.z)
        }
        guard let a=planePoint(center),let b=planePoint(center+SIMD2(16,0)),let c=planePoint(center-SIMD2(0,16)) else {return nil}
        let dx=(viewToWorld*SIMD4(b-a,0)).xyz,dy=(viewToWorld*SIMD4(c-a,0)).xyz
        let x=simd_length(dx),y=simd_length(dy)
        guard x.isFinite,y.isFinite,x>0.000001,y>0.000001 else {return nil}
        return (dx/x,dy/y,SIMD2(x,y)/16)
    }
}

enum BrushDrag {
    static let threshold:Float = 6

    static func offset(delta:SIMD2<Float>,drawing:Bool)->SIMD2<Float>? {
        let distance=simd_length(delta)
        guard distance.isFinite else {return nil}
        guard drawing || distance>threshold else {return nil}
        return distance>threshold ? delta*((distance-threshold)/distance):.zero
    }
}
