import Foundation
import simd

/// Mean-value-coordinate interpolation on a validated simple PCA domain.
/// Original 3D boundary samples stay fixed; new geometry samples a continuous interior field.
enum SmoothSurface {
    static let vertexLimit=4096, triangleLimit=6144, parameterSegmentLimit=2048
    static let targetError:Float=0.001
    enum Failure:Error {case unstable,budget}
    struct Result {
        var vertices:[SIMD3<Float>],uv:[SIMD2<Float>],indices:[UInt32]
        var normals:[SIMD3<Float>],edges:[SIMD2<UInt32>]
        var curves:[[SIMD3<Float>]]
        var limited:Bool
        var networkUnavailable:Bool
    }
    static func position(_ query:SIMD2<Float>,boundary:[SIMD3<Float>],uv:[SIMD2<Float>]) throws -> SIMD3<Float> {
        let n=boundary.count
        var r=[Double](repeating:0,count:n),vx=r,vy=r,t=r
        let scale=max(Float(0.001),uv.map {simd_length($0)}.max() ?? 1)
        let epsilon=Double(scale)*1e-7
        for i in 0..<n {
            vx[i]=Double(uv[i].x-query.x);vy[i]=Double(uv[i].y-query.y)
            r[i]=hypot(vx[i],vy[i])
            if r[i]<epsilon {return boundary[i]}
        }
        for i in 0..<n {
            let j=(i+1)%n,cross=vx[i]*vy[j]-vy[i]*vx[j],dot=vx[i]*vx[j]+vy[i]*vy[j]
            if abs(cross)<epsilon*(r[i]+r[j]),dot<0 {return (boundary[i]*Float(r[j])+boundary[j]*Float(r[i]))/Float(r[i]+r[j])}
            let denominator=r[i]*r[j]+dot
            guard abs(denominator)>1e-20 else {throw Failure.unstable}
            t[i]=cross/denominator
        }
        var sum=Double(0),point=SIMD3<Double>.zero
        for i in 0..<n {
            let w=(t[(i+n-1)%n]+t[i])/r[i]
            sum+=w;point+=SIMD3(Double(boundary[i].x),Double(boundary[i].y),Double(boundary[i].z))*w
        }
        guard sum.isFinite,abs(sum)>1e-12 else {throw Failure.unstable}
        point/=sum
        let result=SIMD3(Float(point.x),Float(point.y),Float(point.z))
        guard result.isFiniteVector else {throw Failure.unstable}
        return result
    }
    static func build(boundary:[SIMD3<Float>],uv originalUV:[SIMD2<Float>],triangles:[UInt32]) throws -> Result {
        var vertices=boundary,uv=originalUV,indices=triangles
        let low=originalUV.reduce(SIMD2<Float>(repeating:.infinity)) {simd_min($0,$1)}
        let high=originalUV.reduce(SIMD2<Float>(repeating:-.infinity)) {simd_max($0,$1)}
        let span=max(high.x-low.x,high.y-low.y)
        var boundaryEdges=Set<UInt64>()
        func key(_ a:UInt32,_ b:UInt32)->UInt64 {UInt64(min(a,b))<<32|UInt64(max(a,b))}
        for i in boundary.indices {boundaryEdges.insert(key(UInt32(i),UInt32((i+1)%boundary.count)))}
        func error() throws -> (Float,Float) {
            var maxError:Float=0,maxEdge:Float=0
            var checked=Set<UInt64>()
            for i in stride(from:0,to:indices.count,by:3) {
                let a=Int(indices[i]),b=Int(indices[i+1]),c=Int(indices[i+2])
                let q=(uv[a]+uv[b]+uv[c])/3
                maxError=max(maxError,simd_distance(try position(q,boundary:boundary,uv:originalUV),(vertices[a]+vertices[b]+vertices[c])/3))
                maxEdge=max(maxEdge,max(simd_distance(uv[a],uv[b]),max(simd_distance(uv[b],uv[c]),simd_distance(uv[c],uv[a]))))
                for (x,y) in [(a,b),(b,c),(c,a)] where checked.insert(key(UInt32(x),UInt32(y))).inserted {
                    let midpoint=(uv[x]+uv[y])/2
                    maxError=max(maxError,simd_distance(try position(midpoint,boundary:boundary,uv:originalUV),(vertices[x]+vertices[y])/2))
                }
            }
            return (maxError,maxEdge)
        }
        let center=boundary.reduce(SIMD3<Float>.zero,+)/Float(boundary.count)
        var areaNormal=SIMD3<Float>.zero
        for i in boundary.indices {areaNormal+=simd_cross(boundary[i]-center,boundary[(i+1)%boundary.count]-center)}
        let planeNormal=simd_length_squared(areaNormal)>1e-15 ? simd_normalize(areaNormal):SIMD3<Float>(0,0,1)
        let planar=boundary.allSatisfy {abs(simd_dot($0-center,planeNormal))<0.00001}
        for _ in 0..<5 {
            let e=try error()
            if e.0<=targetError && (planar || e.1<=span/12) {break}
            guard indices.count/3*4<=triangleLimit else {break}
            var mids:[UInt64:UInt32]=[:],next:[UInt32]=[],newBoundary=Set<UInt64>()
            func midpoint(_ a:UInt32,_ b:UInt32) throws -> UInt32 {
                let k=key(a,b)
                if let cached=mids[k] {return cached}
                guard vertices.count<vertexLimit else {throw Failure.budget}
                let q=(uv[Int(a)]+uv[Int(b)])/2
                let fixed=boundaryEdges.contains(k)
                let p=fixed ? (vertices[Int(a)]+vertices[Int(b)])/2 : try position(q,boundary:boundary,uv:originalUV)
                let index=UInt32(vertices.count);vertices.append(p);uv.append(q);mids[k]=index
                if fixed {newBoundary.insert(key(a,index));newBoundary.insert(key(index,b))}
                return index
            }
            for i in stride(from:0,to:indices.count,by:3) {
                let a=indices[i],b=indices[i+1],c=indices[i+2]
                let ab=try midpoint(a,b),bc=try midpoint(b,c),ca=try midpoint(c,a)
                next += [a,ab,ca,ab,b,bc,ca,bc,c,ab,bc,ca]
            }
            indices=next;boundaryEdges=newBoundary
        }
        var normals=[SIMD3<Float>](repeating:.zero,count:vertices.count),edges:[SIMD2<UInt32>]=[],seen=Set<UInt64>()
        for i in stride(from:0,to:indices.count,by:3) {
            let a=Int(indices[i]),b=Int(indices[i+1]),c=Int(indices[i+2]),normal=simd_cross(vertices[b]-vertices[a],vertices[c]-vertices[a])
            guard normal.isFiniteVector,simd_length_squared(normal)>1e-20 else {throw Failure.unstable}
            for h in [a,b,c] {normals[h]+=normal}
            for (x,y) in [(a,b),(b,c),(c,a)] {if seen.insert(key(UInt32(x),UInt32(y))).inserted {edges.append(SIMD2(UInt32(min(x,y)),UInt32(max(x,y))))}}
        }
        for i in normals.indices {
            guard simd_length_squared(normals[i])>1e-20 else {throw Failure.unstable}
            normals[i]=simd_normalize(normals[i])
        }
        let limited=try error().0>targetError*2
        var curves:[[SIMD3<Float>]]=[]
        var networkUnavailable=false
        // Bucket UV triangles for sampling parameter curves ON the actual fine display mesh.
        let cells=16,extent=simd_max(high-low,SIMD2(repeating:0.00001))
        var buckets=[[Int]](repeating:[],count:cells*cells)
        func cell(_ q:SIMD2<Float>)->SIMD2<Int> {
            let v=(q-low)/extent*Float(cells)
            return SIMD2(min(cells-1,max(0,Int(v.x))),min(cells-1,max(0,Int(v.y))))
        }
        for i in stride(from:0,to:indices.count,by:3) {
            let a=uv[Int(indices[i])],b=uv[Int(indices[i+1])],c=uv[Int(indices[i+2])]
            let lo=cell(simd_min(a,simd_min(b,c))),hi=cell(simd_max(a,simd_max(b,c)))
            for y in lo.y...hi.y {for x in lo.x...hi.x {buckets[y*cells+x].append(i)}}
        }
        func surfacePoint(_ q:SIMD2<Float>) -> SIMD3<Float>? {
            let box=cell(q)
            for i in buckets[box.y*cells+box.x] {
                let a=Int(indices[i]),b=Int(indices[i+1]),c=Int(indices[i+2]),v0=uv[b]-uv[a],v1=uv[c]-uv[a],v2=q-uv[a]
                let den=v0.x*v1.y-v0.y*v1.x
                if abs(den)<1e-14 {continue}
                let y=(v2.x*v1.y-v2.y*v1.x)/den,z=(v0.x*v2.y-v0.y*v2.x)/den,x=1-y-z
                if min(x,min(y,z)) >= -0.0001 {
                    let n=normals[a]*x+normals[b]*y+normals[c]*z
                    guard simd_length_squared(n)>1e-16 else {return nil}
                    return vertices[a]*x+vertices[b]*y+vertices[c]*z+simd_normalize(n)*0.0008
                }
            }
            return nil
        }
        if !limited {
            var segmentCount=0
            for axis in 0..<2 {for line in 1...7 {
                let fixed=low[axis]+extent[axis]*Float(line)/8,other=1-axis
                var intersections:[Float]=[]
                for i in originalUV.indices {
                    let a=originalUV[i],b=originalUV[(i+1)%originalUV.count]
                    if (a[axis]<=fixed && b[axis]>fixed) || (b[axis]<=fixed && a[axis]>fixed) {
                        intersections.append(a[other]+(fixed-a[axis])/(b[axis]-a[axis])*(b[other]-a[other]))
                    }
                }
                intersections.sort()
                guard intersections.count%2==0 else {networkUnavailable=true;continue}
                for k in stride(from:0,to:intersections.count,by:2) {
                    let start=intersections[k],end=intersections[k+1]
                    guard end-start>span*1e-5 else {continue}
                    let count=max(2,Int(ceil((end-start)/max(span/64,0.001))))
                    if segmentCount+count>parameterSegmentLimit || curves.count>=64 {networkUnavailable=true;continue}
                    var curve:[SIMD3<Float>]=[]
                    for j in 0...count {
                        var q=SIMD2<Float>.zero;q[axis]=fixed;q[other]=start+(end-start)*Float(j)/Float(count)
                        if let p=surfacePoint(q) {curve.append(p)} else {curve=[];networkUnavailable=true;break}
                    }
                    if curve.count>1 {curves.append(curve);segmentCount+=count}
                }
            }}
        }
        if networkUnavailable {curves=[]}
        return Result(vertices:vertices,uv:uv,indices:indices,normals:normals,edges:edges,curves:curves,limited:limited,networkUnavailable:networkUnavailable)
    }
    static func reservedVertices(boundaryCount:Int) -> Int {
        let triangles=max(0,boundaryCount-2)
        var levels=0
        while levels<5 {
            let next=levels+1,boundary=boundaryCount*(1<<next),faces=triangles*(1<<(2*next))
            if faces>triangleLimit || (faces+boundary)/2+1>vertexLimit {break}
            levels=next
        }
        return min(vertexLimit,(triangles*(1<<(2*levels))+boundaryCount*(1<<levels))/2+1)
    }
}
