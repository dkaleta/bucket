import * as T from 'three'
import {mergeGeometries} from 'three/addons/utils/BufferGeometryUtils.js'
const V=T.Vector3, PI=Math.PI, {sin,cos,abs,pow}=Math
const paint=(color,map,rough=.72,extra={})=>({color,map,rough,...extra})
const wall='#fdfaf4', trim='#fcfbf7',black='#17191f',iron=paint('#252830',null,.32,{metal:.28}),steel=paint('#c3c4c4',null,.27,{metal:.48}),alum=paint('#bac0c8',null,.31,{metal:.24})
const oak=(i=0)=>paint('#ffffff','oak'+(i%6)),linen=paint('#cbc9cb','weave',.96),dark=paint('#222535','weave',.9),bamboo=paint('#e9c28c','bamboo',.51)
const lit=(color,map,kind='constant')=>paint(color,map,.68,{kind})
const glow=lit('#fff5cc',null,'lamp')
const parts=new Map(),W=4.11,D=3.02,H=2.55
let space=new T.Matrix4(),category='Furnishings'
function group(name,x,y,z,ry,fn){
 const saved=space,old=category
 category=name||old
 space=space.clone().multiply(new T.Matrix4().makeRotationY(ry).setPosition(x,y,z))
 fn();space=saved;category=old
}
function add(m,g,x,y,z,rot){
 if(typeof m==='string')m=paint(m)
 if(rot)g.applyMatrix4(new T.Matrix4().makeRotationFromEuler(new T.Euler(...rot)))
 g.translate(x,y,z).applyMatrix4(space)
 if(!g.index)g.setIndex(Array.from({length:g.attributes.position.count},(_,i)=>i))
 const id=category+JSON.stringify(m)
 if(!parts.has(id))parts.set(id,{category,m,meshes:[]})
 parts.get(id).meshes.push(g)
}
function uvMap(g,fn){
 const {position:p,normal:n,uv}=g.attributes
 for(let i=0;i<p.count;i++)uv.setXY(i,...fn(p.getX(i),p.getY(i),p.getZ(i),n.getX(i),n.getY(i),n.getZ(i),uv.getX(i),uv.getY(i)))
}
function warp(g,fn){
 const p=g.attributes.position
 for(let i=0;i<p.count;i++)p.setXYZ(i,...fn(p.getX(i),p.getY(i),p.getZ(i)))
 g.computeVertexNormals()
}
function box(m,x,y,z,w,h,d,r=0,rot=null,step=.032,deform=null,uv=null){
 r=Math.min(w*.49,h*.49,d*.49,r)
 step=Math.max(step,minStep)
 const dim=[w,h,d],seg=dim.map(a=>Math.ceil((a-2*r)/step)+(r?4:0))
 const g=new T.BoxGeometry(w,h,d,...seg),{position:p,normal:n}=g.attributes
 if(r)for(let i=0;i<p.count;i++){
   let point=new V().fromBufferAttribute(p,i),center=new V()
   for(let j=0;j<3;j++){
    let t=point.getComponent(j),k=Math.round((t/dim[j]+.5)*seg[j])
    let edge=dim[j]/2-r
    const a=k<2?-edge-r*(2-k)/2:k>seg[j]-2?edge+r*(k-seg[j]+2)/2:edge*(2*(k-2)/(seg[j]-4)-1)
    point.setComponent(j,a);center.setComponent(j,T.MathUtils.clamp(a,-edge,edge))
   }
   let norm=point.clone().sub(center).normalize()
   point.copy(center).addScaledVector(norm,r)
   p.setXYZ(i,...point);n.setXYZ(i,...norm)
 }
 if(m.map==='weave'||m.map==='check'||m.map==='cane'||m.map==='bamboo'||uv)uvMap(g,uv||((a,b,c,nx,ny,nz)=>{
   let s=m.map==='bamboo'?1.1:m.map==='check'?.29:m.map==='cane'?.54:.38
   return [(abs(nx)>.7?c:a)/s,(abs(ny)>.7?c:b)/s]
 }))
 if(deform)warp(g,deform)
 add(m,g,x,y,z,rot)
}
function panel(m,x,y,z,w,h,ry=0,step=.025){
 step=Math.max(step,minStep)
 const g=new T.PlaneGeometry(w,h,Math.ceil(w/step),Math.ceil(h/step))
 add(m,g,x,y,z,[0,ry,0])
}
function round(m,x,y,z,r,h,rot=null,rt=r,segments=24){
 add(m,new T.CylinderGeometry(rt,r,h,segments,Math.ceil(h/Math.max(.035,minStep))),x,y,z,rot)
}
function ball(m,x,y,z,w,h,d,rot=null){
 add(m,new T.SphereGeometry(1,minStep?14:24,minStep?9:16).scale(w/2,h/2,d/2),x,y,z,rot)
}
function rod(m,a,b,r,rt=r){
 const A=new V(...a),B=new V(...b),p=A.clone().lerp(B,.5),len=A.distanceTo(B)
 const q=new T.Quaternion().setFromUnitVectors(new V(0,1,0),B.sub(A).normalize())
 add(m,new T.CylinderGeometry(rt,r,len,12,Math.ceil(len/Math.max(.035,minStep))).applyQuaternion(q),...p)
}
function cable(m,r,pts,closed=false){
 const path=new T.CatmullRomCurve3(pts.map(p=>new V(...p)),closed)
 add(m,new T.TubeGeometry(path,Math.max(20,pts.length*5),r,8,closed),0,0,0)
}
const front=[PI/2,0,0],side=[0,0,PI/2]
function ring(m,x,y,z,r,t,rot){
 add(m,new T.TorusGeometry(r,t,8,40),x,y,z,rot)
}
function surface(m,x,y,z,w,d,step=.03,uv=null){
 const g=new T.PlaneGeometry(w,d,Math.ceil(w/step),Math.ceil(d/step))
 if(uv)uvMap(g,uv)
 add(m,g,x,y,z,[-PI/2,0,0])
}

let minStep=0
export function resolution(step){minStep=step}
export function finish(){
 const result=[...parts.values()].map(({category,m,meshes})=>({category,m,g:mergeGeometries(meshes)}))
 parts.clear()
 return result
}
export { paint,wall,trim,black,iron,steel,alum,oak,linen,dark,bamboo,lit,glow,W,D,H,group,add,uvMap,warp,box,panel,round,ball,rod,cable,front,side,ring,surface }
