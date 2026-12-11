import Foundation
import simd

@main struct SpatialInputChecks {
    static func main() throws {
        func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ name: String, tolerance: Float = 0.00005) {
            precondition(simd_distance(a, b) < tolerance, "\(name): \(a) != \(b)")
        }
        func pose(_ position: SIMD3<Float>, yaw: Float = 0, roll: Float = 0) -> simd_float4x4 {
            var m = simd_float4x4(simd_quatf(angle: yaw, axis: SIMD3(0,1,0)) * simd_quatf(angle: roll, axis: SIMD3(0,0,1)))
            m.columns.3 = SIMD4(position, 1)
            return m
        }
        func projection(_ size: SIMD2<Float>) -> simd_float4x4 {
            let f: Float = 1 / tan(.pi / 6), n: Float = 0.01, z: Float = 20
            return simd_float4x4(SIMD4(f / (size.x / size.y),0,0,0), SIMD4(0,f,0,0),
                                 SIMD4(0,0,z/(n-z),-1), SIMD4(0,0,n*z/(n-z),0))
        }
        func projected(_ point: SIMD3<Float>, camera: simd_float4x4, size: SIMD2<Float>) -> SIMD2<Float> {
            let clip = projection(size) * simd_inverse(camera) * SIMD4(point, 1)
            return SIMD2((clip.x/clip.w+1)*size.x/2, (1-clip.y/clip.w)*size.y/2)
        }
        let initial = pose(SIMD3(2,1,3))
        let model = ScreenDepthInput(camera: initial, depth: 0.35)
        for size in [SIMD2<Float>(375,812), SIMD2<Float>(812,375), SIMD2<Float>(768,1024)] {
            let center = size / 2
            func tip(_ camera: simd_float4x4, _ screen: SIMD2<Float>) -> ScreenDepthInput.Tip {
                let ray = ScreenProjection.ray(screen: screen, viewport: size,
                                               inverseProjection: simd_inverse(projection(size)), inverseView: camera)!
                return model.tip(cameraPosition: camera.columns.3.xyz, rayOrigin: camera.columns.3.xyz, rayDirection: ray)!
            }
            let first = tip(initial, center)
            near(first.world, SIMD3(2,1,2.65), "immediate center")
            let start = SIMD2<Float>(60, size.y - 100)
            let target = ScreenDepthInput.screenTarget(center: center, start: start, current: start + SIMD2(45,-30))
            precondition(simd_length(target - (center + SIMD2(45,-30))) < 0.00001, "relative 1:1 without touch-down jump")
            let drag = tip(initial, target)
            precondition(drag.world.x > first.world.x && drag.world.y > first.world.y, "A: right and up")
            precondition(abs(drag.depth - first.depth) < 0.00001, "A: depth fixed")
            precondition(simd_length(projected(drag.world, camera: initial, size: size) - target) < 0.001, "A: screen reprojection")
            let lateral = pose(SIMD3(2.04,1.03,3), yaw: 0.05, roll: 0.03)
            let compensated = tip(lateral, center)
            precondition(abs(compensated.depth - 0.35) < 0.00001, "B: lateral/rotation no depth input")
            precondition(simd_length(projected(compensated.world, camera: lateral, size: size) - center) < 0.001, "B: screen held")
            let forward = pose(SIMD3(2,1,2.8))
            let advanced = tip(forward, center)
            near(advanced.world, SIMD3(2,1,2.45), "C: world advances exactly 20cm")
            precondition(abs(advanced.depth - 0.55) < 0.00001, "C: world depth .55")
            precondition(abs(advanced.cameraDistance - 0.35) < 0.00001, "C: camera distance .35, no double addition/cancellation")
            _ = tip(forward, center)
            near(tip(initial, center).world, first.world, "D: net return, no accumulation")
            let backward = pose(SIMD3(2,1,3.2))
            near(tip(backward, center).world, SIMD3(2,1,2.85), "signed backward")
            var path = StrokePath()
            _ = path.append(first.world)
            _ = path.append(drag.world, spacing: 0.002)
            let retained = path.points
            _ = tip(lateral, center)
            precondition(path.points == retained, "E: samples remain world-space values")
        }
        // A rotated initial forward axis must also produce signed world-space depth.
        let turnedPose = pose(SIMD3(1,2,3), yaw: .pi/2)
        let turned = ScreenDepthInput(camera: turnedPose, depth: 0.35)
        let moved = turned.origin + turned.forward * 0.2
        let turnedTip = turned.tip(cameraPosition: moved, rayOrigin: moved, rayDirection: turned.forward)!
        near(turnedTip.world, turned.origin + turned.forward * 0.55, "rotated initial basis")
        for angle: Float in [0.5, .pi/2, .pi, 2 * .pi, 4 * .pi] {
            let turnedCamera = pose(initial.columns.3.xyz, yaw: angle)
            let ray = -turnedCamera.columns.2.xyz
            let tip = model.tip(cameraPosition: model.origin, rayOrigin: model.origin, rayDirection: ray)
            precondition(tip != nil && abs(tip!.depth - 0.35) < 0.00001, "unrestricted rotation has no depth input")
        }
        precondition(!RawTracking.usable(SIMD3(0.251,0,0), after: .zero))
        precondition(!RawTracking.usable(SIMD3(.nan,0,0), after: nil))
        precondition(model.tip(cameraPosition: SIMD3(2,1,4), rayOrigin: SIMD3(2,1,4), rayDirection: model.forward) != nil, "nominal coordinate must not reject safe camera-relative distance")
        precondition(model.tip(cameraPosition: model.origin, rayOrigin: model.origin, rayDirection: -model.forward) != nil, "180 degree rotation allowed")
        precondition(model.tip(cameraPosition: model.origin, rayOrigin: model.origin, rayDirection: SIMD3(.nan,0,0)) == nil)
        let far = ScreenDepthInput(camera: initial, depth: 4)
        let tooFar = far.origin + far.forward * 2.1
        precondition(far.tip(cameraPosition: tooFar, rayOrigin: tooFar, rayDirection: far.forward) != nil, "no false mixed-coordinate upper bound")
        let shallowRay = simd_normalize(SIMD3<Float>(0.98,0,-0.2))
        precondition(far.tip(cameraPosition: far.origin, rayOrigin: far.origin, rayDirection: shallowRay) != nil, "no near-parallel angle restriction")
        precondition(ScreenProjection.ray(screen: .zero, viewport: .zero, inverseProjection: matrix_identity_float4x4, inverseView: matrix_identity_float4x4) == nil)
        let inherited = ScreenDepthInput(camera: initial, depth: 6.5)
        precondition(abs(inherited.tip(cameraPosition:inherited.origin,rayOrigin:inherited.origin,rayDirection:inherited.forward)!.cameraDistance-6.5)<0.00001,"inherited distance 6...8 remains valid")
        let nearBoundary = ScreenDepthInput(camera: initial, depth: 0.09999999)
        precondition(abs(nearBoundary.tip(cameraPosition:nearBoundary.origin,rayOrigin:nearBoundary.origin,rayDirection:nearBoundary.forward)!.cameraDistance-0.1)<0.00001,"boundary clamp and floating tolerance")
        let farBoundary = ScreenDepthInput(camera: initial, depth: 8.1)
        precondition(abs(farBoundary.tip(cameraPosition:farBoundary.origin,rayOrigin:farBoundary.origin,rayDirection:farBoundary.forward)!.cameraDistance-8)<0.00001,"finite hard far boundary")
        var path = StrokePath()
        precondition(path.append(.zero, spacing: 0.002) == .accepted)
        precondition(path.append(SIMD3(0.001,0,0), spacing: 0.002) == .tooClose)
        for i in 1..<StrokePath.pointLimit { _ = path.append(SIMD3(Float(i)*0.01,0,0)) }
        precondition(path.points.count == StrokePath.pointLimit)
        precondition(path.append(SIMD3(20,0,0)) == .full)
        _ = path.finish(at: SIMD3(21,0,0))
        precondition(path.points.count == StrokePath.pointLimit && path.points.last!.x == 21)
        let geometry = try StrokeMesh.geometry(points: path.points)
        precondition(geometry.vertices.count <= 8194)
        precondition(geometry.indices.allSatisfy { Int($0) < geometry.vertices.count })
        precondition(geometry.normals.allSatisfy { $0.isFiniteVector })
        path.clear(); precondition(path.points.isEmpty)
        print("PASS: A–E math (not physical touch), portrait/landscape reprojection, signed depth, safety, deadband, endpoint and mesh caps")
    }
}
