import * as T from 'three'
import {paint,wall,trim,black,iron,steel,alum,lit,glow,H,add,uvMap,box,panel,round,rod,front,surface,resolution,finish} from '../src/geometry.mjs'
import {rooms,solid,sills,hall,terrace,grounds} from './layout.mjs'
const {sin,cos,PI}=Math, Q=PI/2
resolution(.052)
const office=(await import('../src/model.mjs')).model
const retain=['Wardrobes','Task chair','Ladder shelves','Standing desk','Sofa']
const study=office.filter(p=>retain.includes(p.category)).map(p=>({...p,category:'Office '+p.category,g:p.g.rotateY(PI).translate(5.6,0,8.13)}))
resolution(.105)
const {zone,local,block,wood,walnut,clay,coal,butter,chair,pot}=await import('./furnish.mjs')
function slab(mat,rect,y,thick,step=.19){
 const [x,z,r,b]=rect
 box(mat,(x+r)/2,y-thick/2,(z+b)/2,r-x,thick,b-z,0,null,step)
}
function textureFloor(mat,rect,y,repeat,step){
 const [x,z,r,b]=rect
 surface(mat,(x+r)/2,y,(b+z)/2,r-x,b-z,step,(a,c)=>([(a+(x+r)/2)/repeat,(c-(z+b)/2)/repeat]))
}
const paleTile=paint('#e1e1dc','stone')
function tile(rect,outdoor){
 const [l,t,r,b]=rect
 slab('#afa99b',rect,-.009,.12)
 let nx=Math.round((r-l)/.59),nz=Math.round((b-t)/.59),w=(r-l)/nx,d=(b-t)/nz
 for(let i=0;i<nx;i++)for(let j=0;j<nz;j++){
   let x=l+(i+.5)*w,z=t+(j+.5)*d
   surface(outdoor?paleTile:paint('#c6c5c6','stone'),x,0,z,w-.004,d-.004,.103)
 }
}
zone('Floor',()=>{
 for(let [i,[,,rec]] of rooms.entries())if(i<10){
  if([6,7,8].includes(i))tile(rec,false)
  else {slab('#926c50',rec,-.006,.124);textureFloor(paint('#fbf9f7','parquet'),rec,0,3.04,.071)}
 }
 for(const rec of hall){slab('#926c50',rec,-.006,.124);textureFloor(paint('#fbf9f7','parquet'),rec,0,3.04,.086)}
 for(let {rect} of sills)slab(wood,rect,0,.13)
})
zone('Walls',()=>{
 for(const r of solid)slab(wall,r,H,H+.133,.142)
})
zone('Ceiling',()=>{
 for(const r of [...rooms.slice(0,10).map(i=>i[2]),...hall])slab(wall,r,H+.06,.06,.24)
 for(const [x,z] of [[3.46,6.6],[7.38,2.4],[10.78,2.25],[11.68,6.66],[11.62,9.3],[7.5,7.19],[7.34,11.44],[9.78,9.42],[9.78,5.74],[6.68,5.74],[4.84,15.46]]){
   round(trim,x,H-.027,z,.138,.05)
   round(glow,x,H-.056,z,.123,.012)
 }
})
zone('Trim',()=>{
 for(let [x,z,r,b] of solid){
  const w=r-x,d=b-z
  if(w>d)for(let k of [z-.007,b+.007])box(wood,x+w/2,.037,k,w,.074,.014)
  else for(let k of [x-.007,r+.007])box(wood,k,.037,z+d/2,.014,.074,d)
 }
})
zone('Openings',()=>{
 for(const {rect:[x,z,r,b],axis,type} of sills){
  let w=axis==='v'?b-z:r-x,d=axis==='v'?r-x:b-z,h=type==='G'||type==='S'?2.27:2.1
  local((x+r)/2,(b+z)/2,axis==='v'?Q:0,()=>{
   if(type!=='E')box(wall,0,(H+h)/2,0,w,H-h,d)
   const frame=trim
   for(let s of [-1,1])box(frame,s*(w/2-.022),h/2,0,.057,h,d+.022,.004)
   box(frame,0,h-.024,0,w,.054,d+.023)
   if(type==='E'){
     box(trim,0,1.04,-d/2-.012,w-.077,2.076,.034,.005)
     round(steel,.353,1.056,-d/2-.041,.033,.026,front)
     rod(steel,[.353,1.056,-d/2-.053],[.22,1.056,-d/2-.053],.011)
     round(iron,0,1.55,-d/2-.033,.013,.012,front)
   }else if(type){
     // Openable half of slider is parked over the fixed panel.
     box(alum,0,.012,0,w,.022,d)
     if(type==='S'){
       box(trim,.012,1.12,0,.052,2.22,.082)
       box(paint('#a8dae2',null,.23,{alpha:.16}),w/4,1.12,0,w/2-.056,2.19,.015)
     }
     box(steel,-w/2+.058,1,.038,.021,.22,.038,.004)
   }
  })
 }
})
// The two prints in the photographed office remain on their original walls.
zone('Art',()=>{
 for(const [x,y,z,w,h,a,map] of [[4.739,1.44,8.105,.55,.822,PI,'runner'],[3.09,1.546,5.135,1.22,.608,0,'station']]){
  local(x,z,a,()=>{box(black,0,y,0,w,h,.043,.003);panel(paint('#ffffff',map),0,y,.022,w-.018,h-.018)})
 }
})
zone('Terrace',()=>{for(const r of [rooms[10][2],...terrace])tile(r,true)})
function ground(){
 const shape=new T.Shape(grounds.map(([x,z])=>new T.Vector2(x,-z)))
 const g=new T.ExtrudeGeometry(shape,{depth:.15,bevelEnabled:false})
 uvMap(g,(x,y)=>[x/4,y/4]);add(paint('#e4edcf','grass'),g,0,-.201,0,[-Q,0,0])
}
function fence(a,b){
 let len=Math.hypot(a[0]-b[0],a[1]-b[1]),angle=Math.atan2(a[1]-b[1],b[0]-a[0])
 local((a[0]+b[0])/2,(a[1]+b[1])/2,angle,()=>{
  box('#647166',0,.466,0,len,.93,.055)
  box('#425546',0,.963,0,len,.069,.089)
  for(let i=0;i<=Math.ceil(len/1.53);i++)box(coal,len*(i/Math.ceil(len/1.53)-.5),.51,0,.075,1.08,.087)
  for(let i=0;i<Math.ceil(len/.75);i++){
    const x=Math.min(len/2-.33,-len/2+.34+i*.75)
    if(len>1)box(paint(['#c9d4bb','#c1ccad','#c3ceaa'][i%3],'grass'),x,.478+.025*sin(i),.242,.91,1.17+.09*cos(i*13),.583,.142,null,.12,(u,v,w)=>[u+.021*sin(v*61+w*34),v+.032*sin(28*u+w*88),w+.025*cos(u*34+v*63)])
  }
 })
}
zone('Garden',()=>{
 ground()
 for(let j of [0,1,2,11,12,13,14,15,16,17,18])fence(grounds[j],grounds[(j+1)%grounds.length])
})
zone('Skyline',()=>{
 const vista=new T.CylinderGeometry(33,33,24,112,1,true).scale(-1,1,1)
 uvMap(vista,(x,y,z,nx,ny,nz,u,v)=>[u*6,v])
 add(lit('#f6f7fa','hills'),vista,1,3.8,10)
 surface(lit('#92a768'),1,-.221,10,70,70,8)
 const sky=new T.SphereGeometry(39,44,20).scale(-1,1,1)
 add(lit('#f7f9fa'),sky,1,0,10)
})
// The office module collects its own geometry first. Add apartment furnishings
// only after that collection, so the two exports remain independent.
await import('./living.mjs')
await import('./bedrooms.mjs')
await import('./utility.mjs')
zone('Outdoor furniture',()=>{
 local(.216,20.78,0,()=>{
  round(walnut,0,.043,0,.289,.067)
  round(iron,0,.383,0,.071,.698)
  round(wood,0,.739,0,.565,.064,null,.565,44)
  pot(0,.773,0,.384)
  for(let j=0;j<4;j++){
    let a=PI/4+j*Q
    chair(sin(a)*.885,cos(a)*.885,a,butter)
  }
 })
 block('#baab93',4.176,21.737,2.03,.473,.489)
 for(let j=0;j<5;j++)pot(3.403+j*.385,.412,21.73,.63+.15*sin(j*9),clay)
})
export const model=[...finish(),...study]
