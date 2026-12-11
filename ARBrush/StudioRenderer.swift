import RealityKit
import UIKit
import simd

/// Finite LOD floor tiles on a fixed world lattice. Tile bounds change only at 4 m steps;
/// line coordinates keep the same global phase, never slide continuously with the camera.
@MainActor final class StudioRenderer {
    private let root=AnchorEntity(world:.zero),floorModel=ModelEntity()
    private let grids=[ModelEntity(),ModelEntity(),ModelEntity()]
    private let heights=ModelEntity()
    private var lastOpacity:Float = -1
    private var lastGrid:ReferenceGrid?
    private var lastBlock:SIMD2<Int>?
    init(view:ARView) {
        root.addChild(floorModel);root.addChild(heights);for grid in grids {root.addChild(grid)}
        root.isEnabled=false;view.scene.addAnchor(root)
        floorModel.model=ModelComponent(mesh:.generatePlane(width:256,depth:256),materials:[UnlitMaterial(color:UIColor(white:0.12,alpha:1))])
    }
    func update(enabled:Bool,showGrid:Bool,reference:ReferenceGrid?,camera:SIMD3<Float>,opacity:Float=0.8,spatialGuideVisible:Bool=false) {
        root.isEnabled=enabled
        for grid in grids {grid.isEnabled=showGrid && opacity>0}
        heights.isEnabled=showGrid && opacity>0 && !spatialGuideVisible
        if lastOpacity != opacity {applyOpacity(opacity)}
        guard enabled,let reference else {return}
        let a=reference.axes,delta=camera-reference.origin
        let block=SIMD2(Int(floorf(simd_dot(delta,a[0])/4)),Int(floorf(simd_dot(delta,a[2])/4)))
        guard lastGrid != reference || lastBlock != block else {return}
        lastGrid=reference;lastBlock=block
        let offset=SIMD2(Float(block.x)*4,Float(block.y)*4)
        floorModel.position=reference.world(offset.x,-0.003,offset.y)
        floorModel.orientation=simd_quatf(angle:reference.yaw,axis:SIMD3(0,1,0))
        let levels:[(Float,Float,Float)]=[(4,0.1,0),(32,1,4),(64,4,32)]
        for (i,level) in levels.enumerated() {
            let (half,step,inner)=level
            var vertices:[SIMD3<Float>]=[],indices:[UInt32]=[]
            func line(_ p:SIMD2<Float>,_ q:SIMD2<Float>) {
                let pa=reference.world(p.x,0,p.y),pb=reference.world(q.x,0,q.y),direction=pb-pa
                let side=simd_normalize(simd_cross(direction,SIMD3<Float>(0,1,0)))*max(0.0004,step*0.003)
                let base=UInt32(vertices.count)
                vertices += [pa-side,pa+side,pb-side,pb+side]
                indices += [base,base+1,base+2,base+1,base+3,base+2,base+2,base+1,base,base+2,base+3,base+1]
            }
            let n=Int(half/step)
            for k in -n...n {
                let t=Float(k)*step
                for axis in 0..<2 {
                    func p(_ value:Float)->SIMD2<Float> {axis==0 ? SIMD2(offset.x+t,offset.y+value):SIMD2(offset.x+value,offset.y+t)}
                    if inner>0,abs(t)<=inner {line(p(-half),p(-inner));line(p(inner),p(half))}
                    else {line(p(-half),p(half))}
                }
            }
            var descriptor=MeshDescriptor(name:"World-phase studio LOD floor")
            descriptor.positions=MeshBuffers.Positions(vertices);descriptor.primitives = .triangles(indices)
            var material=UnlitMaterial(color:.gray)
            material.blending = .transparent(opacity:.init(floatLiteral:opacity))
            if let mesh=try? MeshResource.generate(from:[descriptor]) {grids[i].model=ModelComponent(mesh:mesh,materials:[material])}
        }
        var vertices:[SIMD3<Float>]=[],indices:[UInt32]=[]
        for (a,b,n) in reference.heightLines() {
            let side=simd_normalize(simd_cross(b-a,n))*0.001,base=UInt32(vertices.count)
            vertices += [a-side,a+side,b-side,b+side]
            indices += [base,base+1,base+2,base+1,base+3,base+2,base+2,base+1,base,base+2,base+3,base+1]
        }
        var descriptor=MeshDescriptor(name:"Studio bounded height references")
        descriptor.positions=MeshBuffers.Positions(vertices);descriptor.primitives = .triangles(indices)
        if let mesh=try? MeshResource.generate(from:[descriptor]) {heights.model=ModelComponent(mesh:mesh,materials:[])}
        applyOpacity(opacity)
    }
    private func applyOpacity(_ opacity:Float) {
        lastOpacity=opacity
        for (i,model) in (grids+[heights]).enumerated() {
            var material=UnlitMaterial(color:UIColor(white:i==0 ? 0.45:0.75,alpha:1))
            material.blending = .transparent(opacity:.init(floatLiteral:opacity))
            if var component=model.model {component.materials=[material];model.model=component}
        }
    }
}
