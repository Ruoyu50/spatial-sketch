import Foundation
import CoreGraphics
import simd

enum ViewpointChoice:String,CaseIterable {case ar="AR 视角",model="建模视角",front="前视图",side="侧视图",top="顶视图"}
enum ViewProjection:String,CaseIterable {case perspective="透视",orthographic="正交"}
struct ModelViewportCamera {
    var center=SIMD3<Float>.zero
    var radius:Float=0.5
    var viewpoint:ViewpointChoice = .model
    var projection:ViewProjection = .perspective
    func transform(size:CGSize)->simd_float4x4 {
        let direction:SIMD3<Float>
        switch viewpoint {case .front:direction=SIMD3(0,0,1);case .side:direction=SIMD3(1,0,0);case .top:direction=SIMD3(0,1,0);default:direction=simd_normalize(SIMD3(1,0.7,1.3))}
        let distance=max(0.4,radius*3/max(0.2,min(1,Float(size.width/max(1,size.height))))),position=center+direction*distance
        let up=viewpoint == .top ? SIMD3<Float>(0,0,-1):SIMD3<Float>(0,1,0)
        let right=simd_normalize(simd_cross(up,direction)),vertical=simd_cross(direction,right)
        return simd_float4x4(SIMD4(right,0),SIMD4(vertical,0),SIMD4(direction,0),SIMD4(position,1))
    }
    func matrix(size:CGSize)->simd_float4x4 {
        let aspect=max(0.01,Float(size.width/max(1,size.height))),n:Float=0.01,f:Float=1000
        if projection == .orthographic {
            let h=max(0.1,radius*1.5/max(0.2,min(1,aspect))),w=h*aspect
            return simd_float4x4(SIMD4(1/w,0,0,0),SIMD4(0,1/h,0,0),SIMD4(0,0,-2/(f-n),0),SIMD4(0,0,-(f+n)/(f-n),1))
        }
        let scale:Float=1/tan(.pi/6)
        return simd_float4x4(SIMD4(scale/aspect,0,0,0),SIMD4(0,scale,0,0),SIMD4(0,0,(f+n)/(n-f),-1),SIMD4(0,0,2*f*n/(n-f),0))
    }
    func project(_ p:SIMD3<Float>,size:CGSize)->CGPoint? {
        let q=matrix(size:size)*simd_inverse(transform(size:size))*SIMD4(p,1)
        guard q.w>0.00001 else {return nil}
        let ndc=q.xyz/q.w
        guard ndc.isFiniteVector,abs(ndc.x)<=1,abs(ndc.y)<=1,abs(ndc.z)<=1 else {return nil}
        return CGPoint(x:CGFloat((ndc.x+1)/2)*size.width,y:CGFloat((1-ndc.y)/2)*size.height)
    }
    func ray(_ p:CGPoint,size:CGSize)->(SIMD3<Float>,SIMD3<Float>)? {
        guard size.width>0,size.height>0 else {return nil}
        let x=Float(p.x/size.width*2-1),y=Float(1-p.y/size.height*2),inverse=transform(size:size)*simd_inverse(matrix(size:size))
        let a=inverse*SIMD4(x,y,-1,1),b=inverse*SIMD4(x,y,1,1)
        guard abs(a.w)>0.0000001,abs(b.w)>0.0000001 else {return nil}
        let near=a.xyz/a.w,far=b.xyz/b.w,origin=projection == .orthographic ? near:transform(size:size).columns.3.xyz
        let d=far-near
        guard origin.isFiniteVector,d.isFiniteVector,simd_length(d)>0.0001 else {return nil}
        return (origin,simd_normalize(d))
    }
}
