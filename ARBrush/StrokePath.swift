enum BrushStrokeDisplay: String, CaseIterable { case vivid = "鲜明", lit = "立体" }

import simd

/// Samples and mesh vertices share AR world coordinates under a world-origin anchor.
struct StrokePath {
    enum SampleResult: Equatable { case accepted, tooClose, full, invalid }
    static let spacing: Float = 0.005
    static let pointLimit = 1_024
    private(set) var points: [SIMD3<Float>] = []

    mutating func append(_ worldPoint: SIMD3<Float>, spacing: Float = Self.spacing) -> SampleResult {
        guard worldPoint.x.isFinite, worldPoint.y.isFinite, worldPoint.z.isFinite else { return .invalid }
        if let last = points.last {
            let distance = simd_distance(last, worldPoint)
            guard distance >= spacing else { return .tooClose }
        }
        guard points.count < Self.pointLimit else { return .full }
        points.append(worldPoint)
        return .accepted
    }

    /// Preserve the final target without allocating beyond the per-stroke cap.
    mutating func finish(at point: SIMD3<Float>) -> Bool {
        guard !points.isEmpty, point.x.isFinite, point.y.isFinite, point.z.isFinite else { return false }
        guard simd_distance(points.last!, point) >= 0.0001 else { return false }
        if points.count < Self.pointLimit { points.append(point); return true }
        if points.count > 1, simd_distance(points[points.count - 2], point) >= 0.0001 {
            points[points.count - 1] = point
        }
        return false
    }

    mutating func clear() { points.removeAll(keepingCapacity: false) }
}

extension StrokePath {
    static let radius: Float = 0.004

    /// A stroke is picked as a chain of capsules. Keeping a small world-space
    /// radius avoids a screen-sized hit area that could erase distant strokes.
    static func hitDistance(_ points: [SIMD3<Float>], origin: SIMD3<Float>, direction: SIMD3<Float>,radius:Float = Self.radius) -> Float? {
        guard let first = points.first else { return nil }
        let tolerance = radius * 1.5
        var nearest = sphereHit(first - origin, direction: direction, radius: tolerance) ?? .infinity
        var previous = first

        for point in points.dropFirst() {
            let offset = origin - previous
            let segment = point - previous
            let length = simd_length(segment)
            if length > 0.00001 {
                let axis = segment / length
                let along = simd_dot(direction, axis)
                let height = simd_dot(offset, axis)
                let radialDirection = direction - axis * along
                let radialOffset = offset - axis * height
                let a = simd_length_squared(radialDirection)
                let b = simd_dot(radialOffset, radialDirection)
                let c = simd_length_squared(radialOffset) - tolerance * tolerance
                let discriminant = b * b - a * c
                if a > 0.000001, discriminant >= 0 {
                    let root = sqrt(discriminant)
                    for depth in [(-b - root) / a, (-b + root) / a] where depth > 0 && depth < nearest {
                        let position = height + depth * along
                        if position >= 0, position <= length { nearest = depth }
                    }
                }
            }
            if let depth = sphereHit(point - origin, direction: direction, radius: tolerance) {
                nearest = min(nearest, depth)
            }
            previous = point
        }
        return nearest.isFinite ? nearest : nil
    }

    private static func sphereHit(_ offset: SIMD3<Float>, direction: SIMD3<Float>, radius: Float) -> Float? {
        let centerDepth = simd_dot(offset, direction)
        let perpendicular = offset - direction * centerDepth
        let discriminant = radius * radius - simd_length_squared(perpendicular)
        guard discriminant >= 0 else { return nil }
        let halfChord = sqrt(discriminant)
        let entry = centerDepth - halfChord
        let exit = centerDepth + halfChord
        return entry > 0 ? entry : exit > 0 ? exit : nil
    }
}
