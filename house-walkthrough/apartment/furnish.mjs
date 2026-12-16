import * as T from 'three'
import {paint,wall,trim,black,iron,steel,alum,oak,linen,dark,bamboo,lit,glow,H,group,add,uvMap,warp,box,panel,round,ball,rod,cable,front,side,ring,surface,resolution,finish} from '../src/geometry.mjs'
const {sin,cos,PI}=Math, Q=PI/2
const stone=paint('#fffaf6','stone'), wood=oak(3), walnut=paint('#b58364','oak2'), flax=paint('#fffcf0','weave'),moss=paint('#899888','weave'),brick=paint('#cf714c','weave'),butter=paint('#e9b468','weave')
const pale='#faf5e8',coal='#333735',sage='#849884',clay='#bb6445',bronze=paint('#bd8d4a',null,.32,{metal:.35})
const zone=(name,fn)=>group(name,0,0,0,0,fn)
const local=(x,z,a,fn)=>group(null,x,0,z,a,fn)
const block=(mat,x,z,w,d,h,y=0,r=.008)=>box(mat,x,y+h/2,z,w,h,d,r)
function pot(x,y,z,s,vessel=pale){
 local(x,z,0,()=>{
  round(vessel,0,y+s*.157,0,s*.118,s*.32,null,s*.166)
  ring(vessel,0,y+s*.317,0,.164*s,.011*s,front)
  round('#483528',0,y+s*.311,0,.158*s,.012)
  for(let i=0;i<14;i++){
   let a=i*2.39,h=(.36+.33*(i/14)+.13*sin(17*i))*s,l=s*(.295-i*.014)
   const p=[sin(a)*l,y+s*.307+h,cos(a)*l]
   rod('#476541',[0,y+.31*s,0],p,.005*s)
   local(0,0,a,()=>ball(['#486644','#6c8444','#274f3b','#879d59'][i%4],0,p[1],l,.13*s,.378*s,.049*s,[.96-i*.053,0,0]))
  }
 })
}
function books(x,y,z,len,count){
 const palette=['#d85239','#f2e7cb','#244458','#e9d8b8','#813e30','#dba754','#303735','#638b8d','#555074']
 let w=len/count
 for(let i=0;i<count;i++){
  const h=.205+.065*sin(i*1.72)
  box(palette[(i*5+Math.round(x*37)+1000)%palette.length],x-len/2+w*(i+.5),y+h/2,z,w-.003,h,.155)
  box('#e9dcba',x-len/2+w*(i+.5),y+h*.755,z+.079,w-.008,.005,.004)
 }
}
function picture(x,y,z,w,h,a,i){
 group('Prints',x,0,z,a,()=>{
  box(walnut,0,y,0,w,h,.044,.005)
  panel(paint('#ffffff','print'+i),0,y,.023,w-.04,h-.04)
 })
}
function legs(w,d,h,m=walnut){
 for(let a of [-1,1])for(let b of [-1,1])rod(m,[w*a,0,d*b],[w*a*.88,h,d*b*.88],.021,.032)
}
function chair(x,z,a,mat=moss){
 local(x,z,a,()=>{
  legs(.218,.218,.441)
  box(wood,0,.416,0,.445,.054,.448,.025)
  box(mat,0,.464,0,.456,.067,.448,.032)
  for(let s of [-1,1])rod(walnut,[s*.18,.396,.18],[s*.193,.813,.222],.016)
  box(mat,0,.763,.205,.486,.217,.078,.038,[.105,0,0])
 })
}
const graphite='#2b2c2e',top=paint('#36373c','stone'),fawn=paint('#c5a587','oak2'),cream=paint('#f5efe7','weave'),glass=paint('#15161c',null,.17,{metal:.2})
const mirror=paint('#ffffff','mirror',.18)
function bottle(x,y,z,h,c=trim,r=.031,cap=coal){
 round(c,x,y+h*.39,z,r,h*.78,null,r,12)
 round(c,x,y+h*.82,z,r,h*.09,null,r*.52,12)
 round(cap,x,y+h*.925,z,r*.54,h*.15,null,r*.54,12)
 round('#f1ece2',x,y+h*.42,z,r+.001,h*.34,null,r+.001,12)
}
function handle(x,y,z,m=steel,w=.16){
 for(let side of [-1,1])box(m,x+side*(w/2-.009),y,z+.015,.01,.012,.03)
 box(m,x,y,z+.03,w,.012,.012)
}
// Runs with fronts at local z=0. Each row gives the top of a drawer or door.
function fronts(x,width,n,rows,mat,hardware=steel,depth=.56){
 const w=width/n
 let y=.092
 block(mat,x,-depth/2-.023,width-.006,depth-.046,rows.at(-1)-.087,.086,0)
 block('#6b6864',x,-depth/2-.045,width-.026,depth-.09,.09,0,0)
 box(coal,x,(rows.at(-1)+.09)/2,-.042,width-.011,rows.at(-1)-.094,.006)
 for(let top of rows){
  for(let i=0;i<n;i++){
   const k=x+(i+.5-n/2)*w
   box(mat,k,(y+top)/2,-.019,w-.005,top-y-.006,.038)
   if(hardware)handle(k+(i%2?-.21:.21)*w,top>1.3?y+.073:top-.064,0,hardware,Math.min(w*.47,.185))
  }
  y=top
 }
}
function beanbag(x,z,s=1){
 const leather=paint('#b36a42','weave')
 const g=new T.SphereGeometry(1,56,30)
 warp(g,(u,v,w)=>{
   const a=Math.atan2(w,u),k=1+(.054*sin(11*a)+.035*sin(17*a+v*2))*(1-v*v)
   return [s*(u*.535*k+.051*v),s*(.22+.24*v+.14*w+.03*sin(a*7)*(1-v*v)-.13*Math.max(0,v)**7),s*w*.49*k]
 })
 // SphereGeometry duplicates pole vertices at the UV seam. The two
 // duplicates outside the triangle index still need valid glTF normals.
 const n=g.attributes.normal
 n.setXYZ(56,0,1,0)
 n.setXYZ(n.count-57,0,-1,0)
 add(leather,g,x,.048*s,z)
}
function car(x,y,z,s,c){
 local(x,z,0,()=>{
  box(c,0,y+.055*s,0,.32*s,.067*s,.135*s,.022*s)
  box(graphite,.013*s,y+.103*s,0,.154*s,.05*s,.126*s,.018*s)
  box(c,.022*s,y+.13*s,0,.125*s,.012*s,.13*s)
  for(let i of [-1,1])for(let j of [-1,1]){
    round(black,i*.099*s,y+.04*s,j*.066*s,.04*s,.025*s,front,.04*s,12)
    round(steel,i*.099*s,y+.04*s,j*.08*s,.021*s,.006*s,front,.021*s,12)
  }
 })
}
export {T,paint,wall,trim,black,iron,steel,alum,oak,linen,dark,bamboo,lit,glow,H,group,add,uvMap,warp,box,panel,round,ball,rod,cable,front,side,ring,surface,resolution,sin,cos,PI,Q,stone,wood,walnut,flax,moss,brick,butter,pale,coal,sage,clay,bronze,zone,local,block,pot,books,picture,legs,chair,graphite,top,fawn,cream,glass,mirror,bottle,handle,fronts,beanbag,car}
