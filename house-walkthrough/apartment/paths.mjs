import {free} from './layout.mjs'
const step=.075,stride=350,rows=408
const pos=(x,z)=>Math.round((z+5.25)/step)*stride+Math.round((x+11)/step)
const at=i=>[(i%stride)*step-11,Math.floor(i/stride)*step-5.25]
let pass
function init(){
 pass=new Uint8Array(rows*stride)
 for(let i=0;i<pass.length;i++)pass[i]=+free(...at(i))
}
export function line(x,z,u,v){
 const n=Math.max(1,Math.ceil(Math.hypot(x-u,z-v)/.036))
 for(let i=1;i<=n;i++)if(!free(x+(u-x)*i/n,z+(v-z)*i/n))return false
 return true
}
export function route(x,z,tx,tz){
 if(line(x,z,tx,tz))return [[tx,tz]]
 if(!pass)init()
 const start=pos(x,z),prev=new Int32Array(pass.length),queue=new Int32Array(pass.length)
 let best=start,dist=Infinity,count=1
 queue[0]=start;prev[start]=-1
 for(let i=0;i<count;i++){
  const n=queue[i],[a,b]=at(n),d=(tx-a)**2+(tz-b)**2
  if(d<dist){best=n;dist=d}
  if(d<.003)break
  for(const delta of [1,-1,stride,-stride]){
   const j=n+delta
   if(pass[j]&&!prev[j]){prev[j]=n;queue[count++]=j}
  }
 }
 const points=[],result=[]
 for(let i=best;i!==start;i=prev[i])points.push(at(i))
 while(points.length){
   const next=points.findIndex(pair=>line(x,z,...pair))
   if(next<0)break
   ;[x,z]=points[next];result.push([x,z]);points.length=next
 }
 if(free(tx,tz)&&line(x,z,tx,tz))result.push([tx,tz])
 return result
}
