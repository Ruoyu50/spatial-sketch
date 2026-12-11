import SceneKit
import UIKit
import simd

/// Separate bounded viewing scene. Document vertices remain in AR-world coordinates.
@MainActor final class ModelViewportRenderer {
    let view=SCNView()
    private let scene=SCNScene(),camera=SCNNode(),content=SCNNode(),highlight=SCNNode(),guides=SCNNode()
    private var nodes:[UUID:SCNNode]=[:],rendered:[UUID:BezierPath]=[:]
    private var whiteCache:Bool?
    private let topologyNode=SCNNode()
    private var topologyPath:BezierPath?
    private var brushNodes:[SCNNode]=[],brushIDs:[ObjectIdentifier]=[]
    private var brushDisplay:BrushStrokeDisplay?
    private var lastGuide:LatticeDisplay?,lastReference:ReferenceGrid?,lastOpacity:Float = -1
    init() {
        view.scene=scene;view.backgroundColor=UIColor(white:0.14,alpha:1);view.isUserInteractionEnabled=false;view.preferredFramesPerSecond=30;view.rendersContinuously=false
        camera.camera=SCNCamera();scene.rootNode.addChildNode(camera);view.pointOfView=camera
        scene.rootNode.addChildNode(content);scene.rootNode.addChildNode(highlight);scene.rootNode.addChildNode(guides);scene.rootNode.addChildNode(topologyNode)
        let ambient=SCNNode();ambient.light=SCNLight();ambient.light!.type = .ambient;ambient.light!.color=UIColor(white:0.5,alpha:1);scene.rootNode.addChildNode(ambient)
        for (position,intensity) in [(SIMD3<Float>(2,3,4),CGFloat(1100)),(SIMD3<Float>(-2,0,1),CGFloat(350))] {
            let light=SCNNode();light.light=SCNLight();light.light!.type = .directional;light.light!.intensity=intensity;light.simdPosition=position;light.look(at:SCNVector3Zero);scene.rootNode.addChildNode(light)
        }
    }
    func setCamera(_ state:ModelViewportCamera) {camera.camera?.zNear=0.01;camera.camera?.zFar=1000;camera.camera?.usesOrthographicProjection=state.projection == .orthographic;camera.simdTransform=state.transform(size:view.bounds.size);camera.camera?.projectionTransform=SCNMatrix4(state.matrix(size:view.bounds.size));view.setNeedsDisplay()}
    func projectionError(_ state:ModelViewportCamera)->CGFloat {
        let t=state.transform(size:view.bounds.size)
        let samples=[state.center,state.center+t.columns.0.xyz*0.05,state.center+t.columns.1.xyz*0.05]
        return samples.compactMap {p -> CGFloat? in
            guard let expected=state.project(p,size:view.bounds.size) else {return nil}
            let actual=view.projectPoint(SCNVector3(p.x,p.y,p.z))
            return hypot(CGFloat(actual.x)-expected.x,CGFloat(actual.y)-expected.y)
        }.max() ?? .infinity
    }
    func clear() {for node in nodes.values {node.removeFromParentNode()};nodes=[:];rendered=[:];for node in brushNodes {node.removeFromParentNode()};brushNodes=[];brushIDs=[];brushDisplay=nil;highlight.geometry=nil;guides.geometry=nil;lastGuide=nil;lastReference=nil;whiteCache=nil;topologyNode.geometry=nil;topologyPath=nil}
    private func material(_ color:SIMD4<Float>,white:Bool,line:Bool=false)->SCNMaterial {
        let m=SCNMaterial();m.diffuse.contents=white ? UIColor(white:0.85,alpha:1):UIColor(red:CGFloat(color.x),green:CGFloat(color.y),blue:CGFloat(color.z),alpha:1)
        m.transparency=white ? 1:CGFloat(color.w);m.isDoubleSided=true;m.lightingModel=line && !white ? .constant:.physicallyBased;m.roughness.contents=0.65;m.metalness.contents=0;return m
    }
    private func mesh(_ g:FillGeometry.Geometry)->SCNGeometry {
        let v=g.vertices.map {SCNVector3($0.x,$0.y,$0.z)},n=g.normals.map {SCNVector3($0.x,$0.y,$0.z)}
        return SCNGeometry(sources:[SCNGeometrySource(vertices:v),SCNGeometrySource(normals:n)],elements:[SCNGeometryElement(indices:g.indices,primitiveType:.triangles)])
    }
    private func tubes(_ lines:[[SIMD3<Float>]],width:Float)->SCNGeometry? {
        var v:[SIMD3<Float>]=[],n:[SIMD3<Float>]=[],indices:[UInt32]=[]
        for line in lines {
            guard line.count>1,let g=try? StrokeMesh.geometry(points:line,radius:width/2) else {continue}
            guard v.count+g.vertices.count<=8194,indices.count+g.indices.count<=98304 else {return nil}
            let base=UInt32(v.count);v+=g.vertices;n+=g.normals;indices+=g.indices.map {$0+base}
        }
        guard !v.isEmpty,!indices.isEmpty else {return nil}
        return mesh(FillGeometry.Geometry(vertices:v,normals:n,indices:indices,edges:[]))
    }
    func synchronize(_ document:BezierDocument,preview:BezierPath?,white:Bool,topologyID:UUID?,selection:UUID?,face:Int?,grid:ReferenceGrid?,display:LatticeDisplay,dense:Bool,opacity:Float,geometry:(BezierPath)->FillGeometry.Geometry?,outlines:(BezierPath)->[[SIMD3<Float>]],strokes:[(ObjectIdentifier,[SIMD3<Float>],SIMD4<Float>,Float)],strokeDisplay:BrushStrokeDisplay) {
        var paths=document.paths.filter {!document.hiddenSourceIDs.contains($0.id)}
        if let preview {paths.removeAll {$0.id==preview.id};paths.append(preview)}
        let ids=Set(paths.map(\.id))
        for id in Array(nodes.keys) where !ids.contains(id) {nodes[id]?.removeFromParentNode();nodes[id]=nil;rendered[id]=nil}
        for p in paths {
            if rendered[p.id] != p || whiteCache != white {
                let node=nodes[p.id] ?? SCNNode();node.childNodes.forEach {$0.removeFromParentNode()}
                if nodes[p.id]==nil {content.addChildNode(node);nodes[p.id]=node}
                let fillGeometry=p.fill.enabled ? geometry(p):nil
                if let g=fillGeometry {let fill=SCNNode(geometry:mesh(g));fill.geometry?.materials=[material(SIMD4(p.fill.color.x,p.fill.color.y,p.fill.color.z,p.fill.opacity),white:white)];node.addChildNode(fill)}
                if p.stroke.enabled && (!white || fillGeometry==nil) {
                    let lines=outlines(p)
                    if let g=tubes(lines,width:p.stroke.width) {let stroke=SCNNode(geometry:g);g.materials=[material(p.stroke.color,white:white,line:true)];node.addChildNode(stroke)}
                    else if lines.count==1,lines[0].count==1,let point=lines[0].first {let dot=SCNNode(geometry:SCNSphere(radius:CGFloat(p.stroke.width/2)));dot.simdPosition=point;dot.geometry?.materials=[material(p.stroke.color,white:white)];node.addChildNode(dot)}
                }
                rendered[p.id]=p
            }
        }
        let topology=topologyID.flatMap { id in paths.first {$0.id==id} }
        if topologyPath != topology {
            topologyPath=topology
            topologyNode.geometry=nil
            if let topology,let g=geometry(topology),!g.edges.isEmpty,g.edges.count<=4096 {
                let points=g.edges.flatMap {edge in [edge.x,edge.y].map {index -> SCNVector3 in
                    let i=Int(index),p=g.vertices[i]+g.normals[i]*0.0008
                    return SCNVector3(p.x,p.y,p.z)
                }}
                topologyNode.geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:points)],
                    elements:[SCNGeometryElement(indices:Array(0..<UInt32(points.count)),primitiveType:.line)])
                topologyNode.geometry?.materials=[material(SIMD4(0,0.9,1,1),white:false,line:true)]
            }
        }
        highlight.geometry=nil
        if let id=selection,let p=paths.first(where:{$0.id==id}),let g=face.flatMap({f in (try? SolidTopology.from(p)).flatMap {try? SolidTopology.geometry($0,faceID:f)}}) ?? geometry(p) {
            let offset=FillGeometry.Geometry(vertices:zip(g.vertices,g.normals).map {$0+$1*0.0007},normals:g.normals,indices:g.indices,edges:[])
            highlight.geometry=mesh(offset);highlight.geometry?.materials=[material(SIMD4(0.1,1,0.4,0.3),white:false)]
        }
        let strokeIDs=strokes.map { $0.0 }
        let strokesChanged=brushIDs != strokeIDs
        if strokesChanged {
            for node in brushNodes {node.removeFromParentNode()}
            brushNodes=strokes.map { _,points,_,radius in
                let node=SCNNode()
                if points.count==1,let point=points.first {node.geometry=SCNSphere(radius:CGFloat(radius));node.simdPosition=point}
                else {node.geometry=tubes([points],width:2*radius)}
                content.addChildNode(node)
                return node
            }
            brushIDs=strokeIDs
        }
        if strokesChanged || whiteCache != white || brushDisplay != strokeDisplay {
            for (node,stroke) in zip(brushNodes,strokes) {
                let surface=material(stroke.2,white:white)
                if !white && strokeDisplay == .vivid {
                    surface.emission.contents=surface.diffuse.contents
                    surface.emission.intensity=0.45
                }
                node.geometry?.materials=[surface]
            }
            brushDisplay=strokeDisplay
        }
        if grid != lastReference || display != lastGuide || lastOpacity != opacity {
            lastGuide=display;lastReference=grid;lastOpacity=opacity
            if let grid,opacity>0 {
                let lines=dense ? ((try? VolumeLattice.lines(reference:grid,display:display)) ?? []):display.reference(from:grid).latticeLines()
                let vertices=lines.flatMap {[SCNVector3($0.0.x,$0.0.y,$0.0.z),SCNVector3($0.1.x,$0.1.y,$0.1.z)]}
                guides.geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[SCNGeometryElement(indices:Array(0..<UInt32(vertices.count)),primitiveType:.line)])
                guides.geometry?.materials=[material(SIMD4(0.5,0.65,0.8,opacity),white:false,line:true)]
            } else {guides.geometry=nil}
        }
        whiteCache=white;view.setNeedsDisplay()
    }
}
