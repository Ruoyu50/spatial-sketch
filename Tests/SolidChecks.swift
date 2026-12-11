import Foundation
import simd
import CoreGraphics

@main struct SolidChecks {
    static func main() throws {
        var rectangle=BezierPath(color:SIMD4(1,0,0,1))
        rectangle.preset=PresetDefinition(kind:.rectangle,width:0.4,height:0.3,frame:ObjectFrame(center:SIMD3(1,1,-1),u:SIMD3(1,0,0),v:SIMD3(0,0,-1)));rectangle.rebuildPreset()
        let box=try SolidTopology.fromPlanar(rectangle,distance:0.3)
        try SolidTopology.validate(SolidTopology.fromPlanar(rectangle,distance:-0.3))
        precondition(box.vertices.count==8 && box.faces.count==6 && SolidTopology.isBox(box))
        for face in box.faces {
            precondition(face.triangles.count==6 && face.boundary.count==4)
            let n=SolidTopology.normal(face,box)!,center=face.boundary.reduce(SIMD3<Float>.zero) {$0+box.vertices[Int($1)]}/4
            let hit=SolidTopology.hit(box,origin:center+n,ray:-n)!
            precondition(hit.0==face.id,"nearest logical face, not the opposite cap/other triangle")
            let edited=try SolidTopology.extrudeFace(box,id:face.id,distance:0.1)
            try SolidTopology.validate(edited)
            let endID=SolidTopology.nextFaceID(box)
            precondition(edited.faces.count==10 && edited.vertices.count==12)
            precondition(edited.vertices.prefix(box.vertices.count).elementsEqual(box.vertices))
            precondition(edited.faces.filter {$0.id<endID} == box.faces.filter {$0.id != face.id})
            precondition(edited.regionSeams.last==face.boundary)
            precondition(SolidTopology.hit(edited,origin:center+n,ray:-n)?.0==endID)
            _ = try SolidTopology.geometry(edited)
        }
        let firstEnd=SolidTopology.nextFaceID(box)
        let first=try SolidTopology.extrudeFace(box,id:1,distance:0.2)
        let secondEnd=SolidTopology.nextFaceID(first)
        let second=try SolidTopology.extrudeFace(first,id:firstEnd,distance:0.1)
        precondition(second.faces.count==14 && second.vertices.count==16)
        precondition(second.vertices.prefix(first.vertices.count).elementsEqual(first.vertices))
        precondition(second.faces.filter {$0.id<secondEnd} == first.faces.filter {$0.id != firstEnd})
        precondition(second.regionSeams.count==2)
        // An old side remains independently selectable and extrudable.
        let side=try SolidTopology.extrudeFace(second,id:2,distance:0.05)
        precondition(side.faces.count==18 && side.vertices.count==20)
        // Its protrusion now crosses the supporting plane of the matching side of the next segment.
        let sideNormal=SolidTopology.normal(box.faces.first(where:{$0.id==2})!,box)!
        let segmentSide=first.faces.first {$0.id>firstEnd && SolidTopology.normal($0,first).map {simd_dot($0,sideNormal)>0.99} == true}!
        do {_=try SolidTopology.extrudeFace(side,id:segmentSide.id,distance:0.1);preconditionFailure("ambiguous overlap must reject")}
        catch SolidFailure.overlap {}
        do {_=try SolidTopology.extrudeFace(box,id:0,distance:-2);preconditionFailure("inward extrusion must reject")}
        catch SolidFailure.outwardOnly {}
        do {_=try SolidTopology.extrudeFace(box,id:0,distance:5);preconditionFailure("distance limit must reject")}
        catch SolidFailure.outwardOnly {}
        var capped=box
        for id in 6..<SolidTopology.faceLimit {capped.faces.append(SolidFace(id:id,boundary:[],triangles:[]))}
        do {_=try SolidTopology.extrudeFace(capped,id:1,distance:0.1);preconditionFailure("face budget must reject")}
        catch SolidFailure.budget {}

        var curved=BezierPath(color:rectangle.color)
        for point:SIMD3<Float> in [SIMD3(-0.15,0,-0.15),SIMD3(0.15,0.02,-0.15),SIMD3(0.15,0,0.15),SIMD3(-0.15,0.02,0.15)] {precondition(curved.append(point))}
        precondition(curved.close())
        let samples=try BezierTessellation.points(curved),mesh=try FillGeometry.generate(samples)
        print("Curved source: \(mesh.vertices.count) vertices, \(mesh.indices.count/3) triangles, original boundary \(mesh.boundaryCount)")
        let ring=try SolidTopology.boundary(mesh,direction:SIMD3(0,1,0))
        precondition(ring.count>mesh.boundaryCount,"must use refined boundary, not original samples")
        let solid=try SolidTopology.sweep(mesh:mesh,direction:SIMD3(0,1,0),distance:0.15,source:SolidProfile(curved))
        precondition(solid.source!.nodes==curved.nodes)
        try SolidTopology.validate(solid);_ = try SolidTopology.geometry(solid)
        for i in mesh.vertices.indices {precondition(solid.vertices[i]==mesh.vertices[i]);precondition(simd_distance(solid.vertices[i+mesh.vertices.count]-mesh.vertices[i],SIMD3(0,0.15,0))<0.000001)}
        do {_=try SolidTopology.sweep(mesh:mesh,direction:SIMD3(1,0,0),distance:0.15,source:nil);preconditionFailure("unsafe/tangent direction rejected")}catch {}
        do {_=try SolidTopology.sweep(mesh:mesh,direction:SIMD3(0,1,0),distance:0,source:nil);preconditionFailure("zero rejected")}catch {}
        do {_=try SolidTopology.sweep(mesh:FillGeometry.doubleSided(mesh),direction:SIMD3(0,1,0),distance:0.15,source:nil);preconditionFailure("display double-sided copies are not canonical source") }catch {}
        var transformed=solid
        let m=ObjectTransforms.matrix(pivot:SIMD3(0,0,0),kind:.rotate,axis:SIMD3(0,1,0),value:65)
        transformed.transform(m,scale:1);try SolidTopology.validate(transformed)
        precondition(transformed.faces.map(\.id)==solid.faces.map(\.id))
        for viewpoint:ViewpointChoice in [.model,.front,.side,.top] {
            for projection in ViewProjection.allCases {
                for size in [CGSize(width:375,height:812),CGSize(width:812,height:375)] {
                    let camera=ModelViewportCamera(center:SIMD3(1,2,-3),radius:0.4,viewpoint:viewpoint,projection:projection)
                    let target=camera.center+camera.transform(size:size).columns.0.xyz*0.1
                    let pixel=camera.project(target,size:size)!,ray=camera.ray(pixel,size:size)!
                    precondition(simd_length(simd_cross(target-ray.0,ray.1))<0.0001,"active viewport reprojection/ray agree")
                    precondition(abs(camera.project(camera.center,size:size)!.x-size.width/2)<0.01)
                    let left=camera.ray(CGPoint(x:50,y:size.height/2),size:size)!,right=camera.ray(CGPoint(x:size.width-50,y:size.height/2),size:size)!
                    if projection == .orthographic {precondition(simd_dot(left.1,right.1)>0.99999 && simd_distance(left.0,right.0)>0.01)}
                    let gizmos=GizmoGeometry.make(pivot:camera.center,basis:matrix_identity_float3x3,kind:.move,cameraRight:camera.transform(size:size).columns.0.xyz,project:{camera.project($0,size:size)})
                    precondition(!gizmos.isEmpty)
                    for path in gizmos {precondition(GizmoGeometry.hit([path],point:path.points.last!) != nil);precondition(path.movement(path.points.first!,from:path.points.first!)==0)}
                }
            }
        }
        precondition(abs(GizmoGeometry.angleDelta(3.1,-3.1)-0.083185)<0.00001)
        print("PASS: six logical faces/nearest hits/successive region extrusion/side extrusion/limits, curved Bezier Fill refined-ring graph-certified sweep, canonical watertight solid and source retention, invalid direction/zero rejection, transforms (not actual touches)")
    }
}
