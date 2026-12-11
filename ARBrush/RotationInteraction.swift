import Foundation
import CoreGraphics
import simd

enum FreeRotationInput: String { case finger = "手指", phone = "手机" }

struct FingerRotation {
    let basis: simd_float3x3
    private(set) var rotation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    private var count = 0
    private var previous = CGPoint.zero
    private var previousAngle: Float?

    init(basis: simd_float3x3) { self.basis = basis }

    mutating func sample(_ point: CGPoint, second: CGPoint?) {
        let nextCount = second == nil ? 1 : 2
        let angle = second.flatMap { other -> Float? in
            let dx = other.x - point.x, dy = point.y - other.y
            return hypot(dx, dy) >= 12 ? Float(atan2(dy, dx)) : nil
        }
        if count == nextCount {
            if nextCount == 1 {
                let yaw = simd_quatf(angle: Float(point.x - previous.x) * 0.008, axis: basis.columns.1)
                let pitch = simd_quatf(angle: Float(point.y - previous.y) * 0.008, axis: basis.columns.0)
                rotation = simd_normalize(yaw * pitch * rotation)
            } else if let angle, let previousAngle {
                let roll = simd_quatf(angle: GizmoGeometry.angleDelta(previousAngle, angle), axis: basis.columns.2)
                rotation = simd_normalize(roll * rotation)
            }
        }
        count = nextCount
        previous = point
        previousAngle = angle
    }
}

enum RotationPose {
    // R = Rz * Ry * Rx, angles in radians.
    static func quaternion(_ angles: SIMD3<Float>) -> simd_quatf {
        simd_quatf(angle: angles.z, axis: SIMD3(0, 0, 1)) *
        simd_quatf(angle: angles.y, axis: SIMD3(0, 1, 0)) *
        simd_quatf(angle: angles.x, axis: SIMD3(1, 0, 0))
    }

    static func angles(_ rotation: simd_quatf, near reference: SIMD3<Float>? = nil) -> SIMD3<Float> {
        let m = simd_float3x3(rotation)
        let cy = hypot(m.columns.0.x, m.columns.0.y)
        let y = atan2(-m.columns.0.z, cy)
        if cy < 0.00001 {
            let x = reference?.x ?? 0
            let combined = atan2(-m.columns.1.x, m.columns.1.y)
            return SIMD3(wrap(x), y, wrap(combined + (y >= 0 ? x : -x)))
        }
        let primary = SIMD3(atan2(m.columns.1.z, m.columns.2.z), y, atan2(m.columns.0.y, m.columns.0.x))
        guard let reference else {return primary}
        let alternate = SIMD3(wrap(primary.x + .pi), wrap(.pi - y), wrap(primary.z + .pi))
        func distance(_ candidate: SIMD3<Float>) -> Float {
            let d = candidate - reference
            return simd_length_squared(SIMD3(wrap(d.x), wrap(d.y), wrap(d.z)))
        }
        return distance(alternate) < distance(primary) ? alternate : primary
    }

    static func wrap(_ angle: Float) -> Float { atan2(sin(angle), cos(angle)) }
    static func isIdentity(_ q: simd_quatf) -> Bool { simd_length_squared(q.imag) < 1e-10 }
}

/// Absolute displacement from touch-down in the frozen camera plane.
struct PhoneTranslationRotation {
    static let radiansPerMeter: Float = 15 * .pi / 180 / 0.01
    static let deadband: Float = 0.00035
    let origin: SIMD3<Float>
    let basis: simd_float3x3

    func rotation(at position: SIMD3<Float>) -> simd_quatf {
        let offset = position - origin
        var planar = SIMD2(simd_dot(offset,basis.columns.0),simd_dot(offset,basis.columns.1))
        let distance = simd_length(planar)
        planar *= max(0, distance - Self.deadband) / max(distance, Self.deadband)
        let yaw = simd_quatf(angle: planar.x * Self.radiansPerMeter, axis: basis.columns.1)
        let pitch = simd_quatf(angle: -planar.y * Self.radiansPerMeter, axis: basis.columns.0)
        return simd_normalize(yaw * pitch)
    }
}
