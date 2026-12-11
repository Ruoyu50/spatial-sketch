import UIKit
import RealityKit
import ARKit

@MainActor final class PenRenderer {
    private struct Visual {
        let stroke=ModelEntity(), fill=ModelEntity(), wire=ModelEntity(), curves=ModelEntity()
        func release() {for m in [stroke,fill,wire,curves] {m.model=nil;m.removeFromParent()}}
    }
    private let root=AnchorEntity(world:.zero)
    private let whiteLight=DirectionalLight()
    private let whiteFill=SimpleMaterial(color:UIColor(white:0.85,alpha:1),roughness:0.65,isMetallic:false)
    private let whiteStroke=SimpleMaterial(color:UIColor(white:0.85,alpha:1),roughness:0.7,isMetallic:false)
    private var whiteCache=false
    private var models:[UUID:Visual]=[:],rendered:[UUID:BezierPath]=[:]
    private var materials:[SIMD4<Float>:UnlitMaterial]=[:]
    private let preview=Visual(),gridModel=ModelEntity(),fineGridModel=ModelEntity()
    private let gridAxes=[ModelEntity(),ModelEntity(),ModelEntity()]
    private var surfaceCurvesCache=true
    private var gridCache:ReferenceGrid?
    private var gridDenseCache=false
    private var latticeCache=LatticeDisplay()
    private var gridOpacityCache:Float = -1
    private var previewRendered:BezierPath?
    private var previewGeometry:FillGeometry.Geometry?
    private var topologyCache=false
    private var topologySelection:UUID?
    private var fillMeshes:[UUID:FillGeometry.Geometry]=[:]
    private var outlineCache:[UUID:[[SIMD3<Float>]]]=[:]
    private(set) var messages:[UUID:String]=[:]
    private let surfaceHighlight=ModelEntity()
    private var highlightedPath:BezierPath?
    private var highlightedFaceID:Int?
    private let segmentLayer=CAShapeLayer()
    private let candidateLayer=CAShapeLayer(),extrusionLayer=CAShapeLayer(),extrusionLabel=CATextLayer()
    private let gizmoAxes=[CAShapeLayer(),CAShapeLayer(),CAShapeLayer()]
    private let gizmoLabels=[CATextLayer(),CATextLayer(),CATextLayer()]
    private let dot=MeshResource.generateSphere(radius:0.004)
    private let overlay=UIView(),anchorLayer=CAShapeLayer(),handleLayer=CAShapeLayer(),selectedLayer=CAShapeLayer(),snapLayer=CAShapeLayer(),warningLayer=CAShapeLayer()
    init(view:ARView) {
        for m in [preview.stroke,preview.fill,preview.wire,preview.curves,gridModel,fineGridModel] {root.addChild(m)}
        for axis in gridAxes {root.addChild(axis)}
        root.addChild(surfaceHighlight)
        whiteLight.light.intensity=2500;whiteLight.orientation=simd_quatf(from:SIMD3(0,0,-1),to:simd_normalize(SIMD3(-1,-1,-1)));whiteLight.isEnabled=false;root.addChild(whiteLight)
        view.scene.addAnchor(root)
        overlay.frame=view.bounds;overlay.autoresizingMask=[.flexibleWidth,.flexibleHeight];overlay.isUserInteractionEnabled=false;view.addSubview(overlay)
        for (layer,color) in [(anchorLayer,UIColor.white),(handleLayer,UIColor.cyan),(selectedLayer,UIColor.systemGreen),(snapLayer,UIColor.systemPink),(warningLayer,UIColor.systemOrange)] {
            layer.fillColor=UIColor.clear.cgColor;layer.strokeColor=color.cgColor;layer.lineWidth=2;overlay.layer.addSublayer(layer)
        }
        warningLayer.lineDashPattern=[4,3]
        segmentLayer.strokeColor=UIColor.systemGreen.cgColor;segmentLayer.fillColor=UIColor.clear.cgColor;segmentLayer.lineWidth=4;overlay.layer.addSublayer(segmentLayer)
        for layer in [candidateLayer,extrusionLayer] {layer.fillColor=UIColor.clear.cgColor;layer.strokeColor=UIColor.systemYellow.cgColor;layer.lineWidth=3;overlay.layer.addSublayer(layer)}
        extrusionLabel.fontSize=13;extrusionLabel.foregroundColor=UIColor.systemYellow.cgColor;extrusionLabel.contentsScale=view.traitCollection.displayScale;overlay.layer.addSublayer(extrusionLabel)
        for i in 0..<3 {
            let color=[UIColor.systemRed,UIColor.systemGreen,UIColor.systemBlue][i]
            gizmoAxes[i].strokeColor=color.cgColor;gizmoAxes[i].fillColor=UIColor.clear.cgColor;overlay.layer.addSublayer(gizmoAxes[i])
            gizmoLabels[i].string=["X","Y","Z"][i];gizmoLabels[i].fontSize=14;gizmoLabels[i].foregroundColor=color.cgColor;gizmoLabels[i].contentsScale=view.traitCollection.displayScale;overlay.layer.addSublayer(gizmoLabels[i])
        }
    }
    func synchronize(_ document:BezierDocument,candidate:BezierPath?,selectedID:UUID? = nil,topology:Bool=false,surfaceCurves:Bool=true,grid:ReferenceGrid?=nil,gridOpacity:Float=0.8,denseGrid:Bool=false,lattice:LatticeDisplay,surfaceSelectionID:UUID?=nil,surfaceFaceID:Int?=nil,whiteModel:Bool=false) throws {
        let ids=Set(document.paths.map(\.id))
        var hidden=document.hiddenSourceIDs
        if case .loft(let loft)=candidate?.construction,!loft.showSources {hidden.formUnion(loft.sources)}
        for id in Array(models.keys) where !ids.contains(id) {models[id]?.release();models[id]=nil;rendered[id]=nil;fillMeshes[id]=nil;outlineCache[id]=nil;messages[id]=nil}
        for path in document.paths {
            let visual=models[path.id] ?? Visual()
            if models[path.id]==nil {for m in [visual.stroke,visual.fill,visual.wire,visual.curves] {root.addChild(m)};models[path.id]=visual}
            if rendered[path.id] != path || topologyCache != topology || (topology && topologySelection != selectedID) || surfaceCurvesCache != surfaceCurves {
                let mesh=try render(path,into:visual,candidate:false,topology:topology && path.id==selectedID,surfaceCurves:surfaceCurves)
                fillMeshes[path.id]=mesh
                rendered[path.id]=path
            }
            let replaced = hidden.contains(path.id) || (candidate != nil && path.id==candidate?.id)
            visual.stroke.isEnabled = !replaced && (!whiteModel || visual.fill.model==nil);visual.fill.isEnabled = !replaced
            visual.curves.isEnabled = !replaced && !whiteModel
            visual.wire.isEnabled = !replaced && topology && selectedID==path.id
        }
        whiteLight.isEnabled=whiteModel
        if whiteModel || whiteCache != whiteModel {
            for p in document.paths {if let visual=models[p.id] {
                if var m=visual.fill.model {m.materials=whiteModel ? [whiteFill]:[material(SIMD4(p.fill.color.x,p.fill.color.y,p.fill.color.z,p.fill.opacity))];visual.fill.model=m}
                if var m=visual.stroke.model {m.materials=whiteModel ? [whiteStroke]:[material(p.stroke.color)];visual.stroke.model=m}
            }}
        }
        let previousWhiteModel=whiteCache
        whiteCache=whiteModel
        topologyCache=topology;topologySelection=selectedID;surfaceCurvesCache=surfaceCurves
        if let candidate {if previewRendered != candidate {previewGeometry = try render(candidate,into:preview,candidate:true,topology:false,surfaceCurves:false);previewRendered=candidate}} else {clearPreview()}
        if let candidate {
            preview.stroke.isEnabled = !whiteModel || preview.fill.model==nil
            if whiteModel || previousWhiteModel != whiteModel {
                if var m=preview.fill.model {
                    m.materials=whiteModel ? [whiteFill]:[material(SIMD4(candidate.fill.color.x,candidate.fill.color.y,candidate.fill.color.z,min(0.25,candidate.fill.opacity)))]
                    preview.fill.model=m
                }
                if var m=preview.stroke.model {
                    m.materials=whiteModel ? [whiteStroke]:[material(SIMD4(1,0.8,0.1,1))]
                    preview.stroke.model=m
                }
            }
        }
        let guideModels=[gridModel,fineGridModel]+gridAxes
        for model in guideModels {model.isEnabled=grid != nil && gridOpacity>0}
        fineGridModel.isEnabled=grid != nil && gridOpacity>0 && !denseGrid
        let fixedGrid=grid
        let displayGrid=grid.map {lattice.reference(from:$0)}
        let geometryChanged=displayGrid != nil && (displayGrid != gridCache || denseGrid != gridDenseCache || (denseGrid && lattice != latticeCache))
        if let grid=displayGrid,geometryChanged {
            gridCache=grid;gridDenseCache=denseGrid;latticeCache=lattice
            gridModel.model=ModelComponent(mesh:try lineMesh(denseGrid ? try VolumeLattice.lines(reference:fixedGrid ?? grid,display:lattice):grid.latticeLines(),width:denseGrid ? min(0.0015,lattice.spacing*0.01):0.0015),materials:[])
            fineGridModel.model=ModelComponent(mesh:try lineMesh(grid.floorLines(),width:0.0007),materials:[])
            for i in 0..<3 {
                let axis=grid.axes[i],normal=grid.axes[(i+1)%3],other=grid.axes[(i+2)%3]
                let fixed=fixedGrid ?? grid
                let a=i==1 ? fixed.origin:fixed.origin-axis*grid.halfExtent,b=fixed.origin+axis*(i==1 ? lattice.height:grid.halfExtent)
                gridAxes[i].model=ModelComponent(mesh:try lineMesh([(a,b,normal),(a,b,other)],width:0.002),materials:[])
            }
        }
        if geometryChanged || gridOpacityCache != gridOpacity {
            gridOpacityCache=gridOpacity
            for (index,model) in guideModels.enumerated() {
                var color=index==0 ? SIMD4<Float>(0.75,0.85,0.95,gridOpacity):SIMD4<Float>(0.40,0.52,0.64,gridOpacity)
                if index>=2 {color=SIMD4(0.1,0.1,0.1,gridOpacity);color[index-2]=1}
                if var component=model.model {component.materials=[guideMaterial(color)];model.model=component}
            }
        }
        if let id=surfaceSelectionID,let path=document.paths.first(where:{$0.id==id && $0.fill.enabled}),!hidden.contains(id),let front=surfaceFaceID.flatMap {face in (try? SolidTopology.from(path)).flatMap {try? SolidTopology.geometry($0,faceID:face)}} ?? fillMeshes[id],front.vertices.count<=SmoothSurface.vertexLimit,front.indices.count<=SmoothSurface.triangleLimit*3 {
            if highlightedPath != path || highlightedFaceID != surfaceFaceID {
                // One disposable selection visual, canonical mesh only; never mutate Fill style.
                let count=UInt32(front.vertices.count),offset:Float=0.0006
                let positions=zip(front.vertices,front.normals).map {$0+$1*offset}+zip(front.vertices,front.normals).map {$0-$1*offset}
                var indices=front.indices
                for i in stride(from:0,to:front.indices.count,by:3) {indices += [front.indices[i]+count,front.indices[i+2]+count,front.indices[i+1]+count]}
                var mesh=MeshDescriptor(name:"Whole logical Fill selection")
                mesh.positions=MeshBuffers.Positions(positions);mesh.normals=MeshBuffers.Normals(front.normals+front.normals.map {-$0});mesh.primitives = .triangles(indices)
                surfaceHighlight.model=ModelComponent(mesh:try MeshResource.generate(from:[mesh]),materials:[material(SIMD4(0.1,1,0.45,0.28))]);highlightedPath=path;highlightedFaceID=surfaceFaceID
            }
            surfaceHighlight.isEnabled=true
        } else {surfaceHighlight.isEnabled=false;surfaceHighlight.model=nil;highlightedPath=nil}
        if document.paths.isEmpty {materials.removeAll()}
    }
    @discardableResult private func render(_ path:BezierPath,into visual:Visual,candidate:Bool,topology:Bool,surfaceCurves:Bool) throws -> FillGeometry.Geometry? {
        let points=try BezierTessellation.points(path)
        let built = path.construction != nil ? try ModelingGeometry.generate(path):nil
        if !candidate {outlineCache[path.id]=built?.strokeLines ?? [points]}
        let strokeMaterial=material(candidate ? SIMD4(1,0.8,0.1,1):path.stroke.color)
        if let built,path.stroke.enabled || candidate {
            visual.stroke.model=ModelComponent(mesh:try joinedStroke(built.strokeLines,radius:path.stroke.width/2),materials:[strokeMaterial]);visual.stroke.position = .zero;visual.stroke.scale=SIMD3(repeating:1)
        } else if path.stroke.enabled || candidate,let first=points.first {
            if points.count==1 {visual.stroke.model=ModelComponent(mesh:dot,materials:[strokeMaterial]);visual.stroke.position=first;visual.stroke.scale=SIMD3(repeating:path.stroke.width/0.008)}
            else {visual.stroke.model=ModelComponent(mesh:try StrokeMesh.generate(points:points,radius:path.stroke.width/2),materials:[strokeMaterial]);visual.stroke.position = .zero;visual.stroke.scale=SIMD3(repeating:1)}
        } else {visual.stroke.model=nil}
        visual.fill.model=nil;visual.wire.model=nil;visual.curves.model=nil
        guard path.closed,path.fill.enabled || topology else {messages[path.id]=nil;return nil}
        do {
            let geometry:FillGeometry.Geometry
            if let built {geometry=built.geometry}
            else if let old=rendered[path.id],old.nodes==path.nodes,old.closed==path.closed,old.construction==path.construction,let cached=fillMeshes[path.id] {geometry=cached}
            else {geometry=try FillGeometry.generate(points)}
            if path.fill.enabled {
                var descriptor=MeshDescriptor(name:"Double-sided editable path Fill")
                let twoSided=FillGeometry.doubleSided(geometry)
                descriptor.positions=MeshBuffers.Positions(twoSided.vertices)
                descriptor.normals=MeshBuffers.Normals(twoSided.normals)
                descriptor.primitives = .triangles(twoSided.indices)
                let alpha=candidate ? min(0.25,path.fill.opacity):path.fill.opacity
                let color=SIMD4(path.fill.color.x,path.fill.color.y,path.fill.color.z,alpha)
                visual.fill.model=ModelComponent(mesh:try MeshResource.generate(from:[descriptor]),materials:[material(color)])
                visual.fill.position = .zero
            }
            var feedback=geometry.surfaceIssue
            if topology && geometry.edges.count<=4096 {
                let lines=geometry.edges.map {edge -> (SIMD3<Float>,SIMD3<Float>,SIMD3<Float>) in
                    let a=Int(edge.x),b=Int(edge.y),sum=geometry.normals[a]+geometry.normals[b]
                    let n=simd_length_squared(sum)>0.00001 ? simd_normalize(sum):geometry.normals[a]
                    return (geometry.vertices[a]+n*0.0008,geometry.vertices[b]+n*0.0008,n)
                }
                visual.wire.model=ModelComponent(mesh:try lineMesh(lines,width:0.0006),materials:[material(SIMD4(0,0.9,1,1))])
            }
            if topology && geometry.edges.count>4096 {feedback=feedback ?? "三角拓扑超过显示上限，保留 Fill 与参数线"}
            if surfaceCurves,path.fill.enabled,!candidate,!geometry.parameterCurves.isEmpty {
                var lines:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)]=[]
                let sum=geometry.normals.reduce(SIMD3<Float>.zero,+)
                let normal=simd_length_squared(sum)>1e-12 ? simd_normalize(sum):geometry.normals[0]
                for curve in geometry.parameterCurves {
                    for i in 1..<curve.count {lines.append((curve[i-1],curve[i],normal))}
                }
                visual.curves.model=ModelComponent(mesh:try lineMesh(lines,width:0.0006),materials:[material(SIMD4(0.05,0.8,0.95,0.65))])
            }
            if !candidate {messages[path.id]=feedback}
            return geometry
        } catch let failure as FillGeometry.Failure {
            if !candidate {messages[path.id]=path.nodes.count<3 && path.stroke.enabled ? nil:failure.rawValue}
            return nil
        }
    }
    func geometry(for path:BezierPath) -> FillGeometry.Geometry? {
        guard path.closed else {return nil}
        if previewRendered==path,let previewGeometry {return previewGeometry}
        if rendered[path.id]==path,let cached=fillMeshes[path.id] {return cached}
        guard let points=try? BezierTessellation.points(path) else {return nil}
        if path.construction != nil {return try? ModelingGeometry.generate(path).geometry}
        return try? FillGeometry.generate(points)
    }
    func outlines(for path:BezierPath)->[[SIMD3<Float>]] {
        if rendered[path.id]==path,let cached=outlineCache[path.id] {return cached}
        if path.construction != nil {return (try? ModelingGeometry.generate(path).strokeLines) ?? []}
        return (try? BezierTessellation.points(path)).map {[$0]} ?? []
    }
    private func joinedStroke(_ lines:[[SIMD3<Float>]],radius:Float) throws -> MeshResource {
        var positions:[SIMD3<Float>]=[],normals:[SIMD3<Float>]=[],indices:[UInt32]=[]
        for line in lines where line.count>1 {
            let g=try StrokeMesh.geometry(points:line,radius:radius),base=UInt32(positions.count)
            guard positions.count+g.vertices.count<=8194,indices.count+g.indices.count<=98304 else {throw ModelingFailure.budget}
            positions += g.vertices;normals += g.normals;indices += g.indices.map {$0+base}
        }
        var descriptor=MeshDescriptor(name:"Bounded modeled object outline")
        descriptor.positions=MeshBuffers.Positions(positions);descriptor.normals=MeshBuffers.Normals(normals);descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from:[descriptor])
    }
    /// Guide slider values never enter the object material dictionary.
    private func guideMaterial(_ color:SIMD4<Float>)->UnlitMaterial {
        var m=UnlitMaterial(color:UIColor(red:CGFloat(color.x),green:CGFloat(color.y),blue:CGFloat(color.z),alpha:1))
        if color.w<1 {m.blending = .transparent(opacity:.init(floatLiteral:color.w))}
        return m
    }
    private func material(_ color:SIMD4<Float>) -> UnlitMaterial {
        if let cached=materials[color] {return cached}
        var m=UnlitMaterial(color:UIColor(red:CGFloat(color.x),green:CGFloat(color.y),blue:CGFloat(color.z),alpha:1))
        if color.w<1 {m.blending = .transparent(opacity:.init(floatLiteral:color.w))}
        if materials.count>=64 {materials.removeAll()}
        materials[color]=m;return m
    }
    private func lineMesh(_ lines:[(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>)],width:Float) throws -> MeshResource {
        var vertices:[SIMD3<Float>]=[],indices:[UInt32]=[]
        for (a,b,n) in lines.prefix(4096) {
            let cross=simd_cross(b-a,n)
            guard simd_length_squared(cross)>1e-12 else {continue}
            let side=simd_normalize(cross)*width/2,base=UInt32(vertices.count)
            vertices += [a-side,a+side,b-side,b+side]
            indices += [base,base+1,base+2,base+1,base+3,base+2,base+2,base+1,base,base+2,base+3,base+1]
        }
        var d=MeshDescriptor(name:"Bounded actual topology / reference lines")
        d.positions=MeshBuffers.Positions(vertices);d.primitives = .triangles(indices)
        return try MeshResource.generate(from:[d])
    }
    func raiseOverlay(in view:ARView) {view.bringSubviewToFront(overlay)}
    func clearPreview() {previewRendered=nil;previewGeometry=nil;for m in [preview.stroke,preview.fill,preview.wire,preview.curves] {m.model=nil}}
    func updateOverlay(_ document:BezierDocument,selection:PathSelection?,view:ARView,show:Bool,objectID:UUID?=nil,editing:Bool=true,multiple:Set<Int>=[],handles:Bool=true,snap:SnapTarget?=nil,objects:Set<UUID>=[],pivot:SIMD3<Float>?=nil,axisBasis:simd_float3x3=matrix_identity_float3x3,activeAxis:TransformAxis = .free,curveCandidate:CurveLocation?=nil,extrusionGuide:(CGPoint,CGPoint)?=nil,penCandidate:PenCandidate?=nil,selectedSegment:CurveLocation?=nil,projection:((SIMD3<Float>)->CGPoint?)?=nil,gizmos:[ScreenGizmo]=[]) {
        for i in 0..<3 {gizmoAxes[i].path=nil;gizmoLabels[i].isHidden=true}
        extrusionLabel.isHidden=true
        let candidate=UIBezierPath(),extrusion=UIBezierPath(),segmentPath=UIBezierPath()
        let anchors=UIBezierPath(),handlePath=UIBezierPath(),selected=UIBezierPath(),snapped=UIBezierPath(),warning=UIBezierPath()
        if view.window != nil {
            func project(_ p:SIMD3<Float>)->CGPoint? {
                if let projection {return projection(p)}
                guard let frame=view.session.currentFrame,let scene=view.window?.windowScene,simd_dot(p-frame.camera.transform.columns.3.xyz,-frame.camera.transform.columns.2.xyz)>0 else {return nil}
                return frame.camera.projectPoint(p,orientation:scene.effectiveGeometry.interfaceOrientation,viewportSize:view.bounds.size)
            }
            for path in document.paths where !path.stroke.enabled && path.fill.enabled && messages[path.id] != nil {
                if let samples=try? BezierTessellation.points(path) {
                    var started=false
                    for sample in samples {if let p=project(sample) {if !started {warning.move(to:p);started=true}else {warning.addLine(to:p)}}else {started=false}}
                }
            }
            if show {
                let id=objectID ?? selection?.pathID
                if let pivot,let p=project(pivot) {selected.move(to:CGPoint(x:p.x-8,y:p.y));selected.addLine(to:CGPoint(x:p.x+8,y:p.y));selected.move(to:CGPoint(x:p.x,y:p.y-8));selected.addLine(to:CGPoint(x:p.x,y:p.y+8))}
                for gizmo in gizmos {
                    let i=gizmo.axis == .x ? 0:gizmo.axis == .y ? 1:2,line=UIBezierPath()
                    for (j,p) in gizmo.points.enumerated() {if j==0 {line.move(to:p)}else {line.addLine(to:p)}}
                    if gizmo.kind == .move,let a=gizmo.points.first,let b=gizmo.points.last {
                        let dx=b.x-a.x,dy=b.y-a.y,l=max(1,hypot(dx,dy)),x=dx/l,y=dy/l
                        line.move(to:CGPoint(x:b.x-x*12-y*5,y:b.y-y*12+x*5));line.addLine(to:b);line.addLine(to:CGPoint(x:b.x-x*12+y*5,y:b.y-y*12-x*5))
                    }
                    gizmoAxes[i].path=line.cgPath;gizmoAxes[i].lineWidth=activeAxis==gizmo.axis ? 4:2.5
                    if let p=gizmo.points.last {gizmoLabels[i].frame=CGRect(x:p.x-7,y:p.y-7,width:18,height:18);gizmoLabels[i].isHidden=false}
                }
                for path in document.paths where path.id==id || objects.contains(path.id) {
                    if !editing || path.id != id {
                        let outlines=outlines(for:path)
                        for samples in outlines {var started=false
                        for sample in samples {if let p=project(sample) {if !started {selected.move(to:p);started=true}else {selected.addLine(to:p)}}else {started=false}}}
                    } else {
                        for (i,node) in path.nodes.enumerated() {
                            guard let p=project(node.position) else {continue}
                            anchors.append(UIBezierPath(ovalIn:CGRect(x:p.x-5,y:p.y-5,width:10,height:10)))
                            if multiple.contains(i) {selected.append(UIBezierPath(ovalIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20)))}
                            if handles,let selection,selection.node==i,selection.pathID==path.id {
                                for (part,world) in [(ControlPart.incoming,node.incoming),(.outgoing,node.outgoing)] {
                                    if let q=project(world) {
                                        handlePath.move(to:p);handlePath.addLine(to:q);handlePath.append(UIBezierPath(rect:CGRect(x:q.x-5,y:q.y-5,width:10,height:10)))
                                        if selection.part==part {selected.append(UIBezierPath(ovalIn:CGRect(x:q.x-10,y:q.y-10,width:20,height:20)))}
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if let segment=selectedSegment,let path=document.paths.first(where:{$0.id==objectID}),path.nodes.indices.contains(segment.segment) {
                let a=path.nodes[segment.segment],b=path.nodes[(segment.segment+1)%path.nodes.count]
                var started=false
                for j in 0...64 {if let p=project(CurveInteraction.point(a,b,t:Float(j)/64)) {if !started {segmentPath.move(to:p);started=true}else {segmentPath.addLine(to:p)}}else {started=false}}
            }
            if let point=penCandidate?.point,let tangent=penCandidate?.tangent {
                if let a=project(point-tangent),let b=project(point+tangent),let p=project(point) {
                    handlePath.move(to:a);handlePath.addLine(to:b)
                    for q in [a,b] {handlePath.append(UIBezierPath(rect:CGRect(x:q.x-6,y:q.y-6,width:12,height:12)))}
                    candidate.append(UIBezierPath(ovalIn:CGRect(x:p.x-8,y:p.y-8,width:16,height:16)))
                }
            }
            if let hit=curveCandidate,let path=document.paths.first(where:{$0.id==objectID}),path.nodes.indices.contains(hit.segment) {
                let a=path.nodes[hit.segment],b=path.nodes[(hit.segment+1)%path.nodes.count]
                var started=false
                for j in 0...64 {if let p=project(CurveInteraction.point(a,b,t:Float(j)/64)) {if !started {candidate.move(to:p);started=true}else {candidate.addLine(to:p)}}else {started=false}}
                if let p=project(hit.world) {candidate.append(UIBezierPath(ovalIn:CGRect(x:p.x-8,y:p.y-8,width:16,height:16)))}
            }
            if let (start,end)=extrusionGuide {
                extrusion.move(to:start);extrusion.addLine(to:end)
                let dx=end.x-start.x,dy=end.y-start.y,length=max(1,hypot(dx,dy)),u=CGPoint(x:dx/length,y:dy/length)
                extrusion.move(to:CGPoint(x:end.x-u.x*14-u.y*7,y:end.y-u.y*14+u.x*7));extrusion.addLine(to:end)
                extrusion.addLine(to:CGPoint(x:end.x-u.x*14+u.y*7,y:end.y-u.y*14-u.x*7))
                extrusion.append(UIBezierPath(ovalIn:CGRect(x:end.x-18,y:end.y-18,width:36,height:36)))
                extrusionLabel.string=L10n.text("高度");extrusionLabel.frame=CGRect(x:min(view.bounds.width-70,max(4,end.x+20)),y:end.y-10,width:64,height:20);extrusionLabel.isHidden=false
            }
            if let snap,let p=project(snap.point) {snapped.append(UIBezierPath(ovalIn:CGRect(x:p.x-13,y:p.y-13,width:26,height:26)))}
        }
        CATransaction.begin();CATransaction.setDisableActions(true)
        segmentLayer.path=segmentPath.cgPath;candidateLayer.path=candidate.cgPath;extrusionLayer.path=extrusion.cgPath
        anchorLayer.path=anchors.cgPath;handleLayer.path=handlePath.cgPath;selectedLayer.path=selected.cgPath;snapLayer.path=snapped.cgPath;warningLayer.path=warning.cgPath
        CATransaction.commit()
    }
}
