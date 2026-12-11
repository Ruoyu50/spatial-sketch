import RealityKit
import simd

/// Eight-sided capped tube, with a transported frame to avoid sudden ring rotation.
/// At 1,024 points this is at most 8,194 vertices and 16,384 triangles.
enum StrokeMesh {
    struct Geometry {
        let vertices: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let indices: [UInt32]
    }
    enum GeometryError: Error { case invalidPoints }

    static func geometry(points: [SIMD3<Float>], radius: Float = StrokePath.radius) throws -> Geometry {
        guard (2...StrokePath.pointLimit).contains(points.count),
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              zip(points, points.dropFirst()).allSatisfy({ simd_distance($0, $1) >= 0.0001 }) else {
            throw GeometryError.invalidPoints
        }
        let sides = 8
        var vertices: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(points.count * sides + 2)
        normals.reserveCapacity(points.count * sides + 2)
        indices.reserveCapacity(points.count * sides * 6)
        var previousNormal: SIMD3<Float>?
        var tangents: [SIMD3<Float>] = []
        for i in points.indices {
            let outgoing = i + 1 < points.count ? points[i + 1] - points[i] : points[i] - points[i - 1]
            let incoming = i > 0 ? points[i] - points[i - 1] : outgoing
            let average = simd_normalize(incoming) + simd_normalize(outgoing)
            let tangent = simd_length_squared(average) > 0.0001 ? simd_normalize(average) : simd_normalize(outgoing)
            tangents.append(tangent)
            let reference = previousNormal ?? (abs(tangent.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0))
            var normal = reference - tangent * simd_dot(reference, tangent)
            if simd_length_squared(normal) < 0.0001 {
                let axis = abs(tangent.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
                normal = axis - tangent * simd_dot(axis, tangent)
            }
            normal = simd_normalize(normal)
            previousNormal = normal
            let binormal = simd_cross(tangent, normal)
            for side in 0..<sides {
                let angle = Float(side) * 2 * .pi / Float(sides)
                let radial = normal * cos(angle) + binormal * sin(angle)
                vertices.append(points[i] + radial * radius)
                normals.append(radial)
            }
        }
        for ring in 0..<(points.count - 1) {
            for side in 0..<sides {
                let a = UInt32(ring * sides + side)
                let b = UInt32(ring * sides + (side + 1) % sides)
                let c = a + UInt32(sides)
                let d = b + UInt32(sides)
                indices.append(contentsOf: [a, b, c, b, d, c])
            }
        }
        let start = UInt32(vertices.count)
        vertices.append(points[0]); normals.append(-tangents[0])
        let end = UInt32(vertices.count)
        vertices.append(points[points.count - 1]); normals.append(tangents[tangents.count - 1])
        for side in 0..<sides {
            let a = UInt32(side), b = UInt32((side + 1) % sides)
            let offset = UInt32((points.count - 1) * sides)
            indices.append(contentsOf: [start, b, a, end, offset + a, offset + b])
        }
        return Geometry(vertices: vertices, normals: normals, indices: indices)
    }

    static func generate(points: [SIMD3<Float>], radius: Float = StrokePath.radius) throws -> MeshResource {
        let geometry = try geometry(points: points, radius: radius)
        var descriptor = MeshDescriptor(name: "Brush tube")
        descriptor.positions = MeshBuffers.Positions(geometry.vertices)
        descriptor.normals = MeshBuffers.Normals(geometry.normals)
        descriptor.primitives = .triangles(geometry.indices)
        return try MeshResource.generate(from: [descriptor])
    }
}
