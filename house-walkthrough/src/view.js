import * as T from 'three'
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js'

const $=s=>document.querySelector(s), canvas=$('canvas'),buttons=[...document.querySelectorAll('nav button')]
const hint=$('#hint'),dialog=$('dialog'),touch=matchMedia('(pointer:coarse)').matches
const clamp=T.MathUtils.clamp,vec=(x,y,z)=>new T.Vector3(x,y,z),{sin,cos,atan2,PI,hypot}=Math
const center=vec(2.055,.735,1.51),scene=new T.Scene(),eye=new T.PerspectiveCamera(64,1,.022,60),plan=new T.OrthographicCamera()
let renderer,room,current=0,dirty=true,lights=true,cam=eye
const presets=[
 [.48,1.514,2.51,1.015,-.271],
 [2.171,1.19,1.113,0,-.224],
 [2.68,1.124,2.574,-.26,-.103]
]
let x,y,z,yaw,pitch,az=-.51,el=.855,zoom=1,goal=1.54,route=[],drag,last=0,timer
const keys=new Set(),ray=new T.Raycaster(),floor=new T.Plane(vec(0,1,0),0)
const marker=new T.Mesh(new T.RingGeometry(.063,.074,48),new T.MeshBasicMaterial({color:0xffffff,transparent:true,opacity:.85}))
marker.rotation.x=-PI/2;marker.visible=false;scene.add(marker)
const blockers=[[0,.458,0,1.654],[1.26,3.11,0,.847],[3.62,4.11,0,1.022],[1.31,3.728,2.126,3.02]]
const obstacles=blockers.map(([l,r,t,d],i)=>new T.Box3(vec(l,0,t),vec(r,[2,.765,2,.405][i],d)))
function free(a,b){
 if(a<.165||a>3.945||b<.165||b>2.855)return false
 if(hypot(a-2.155,b-1.23)<.433)return false
 return !blockers.some(([l,r,t,d])=>hypot(a-clamp(a,l,r),b-clamp(b,t,d))<.142)
}
// A short grid search keeps click-to-walk paths clear of the furniture.
function path(a,b,tx,tz){
 const step=.05,id=(i,j)=>j*84+i,p=id(Math.round(a/step),Math.round(b/step))
 const prev=new Map([[p,null]]),queue=[p],coord=n=>[n%84*step,Math.floor(n/84)*step]
 let best=p,dist=100
 for(let k=0;k<queue.length;k++){
   let n=queue[k],[u,v]=coord(n),d=hypot(tx-u,tz-v)
   if(d<dist){best=n;dist=d}
   if(d<.036)break
   for(let delta of [-84,1,84,-1,-83,85,83,-85]){
     let m=n+delta
     if(!prev.has(m)&&free(...coord(m))){queue.push(m);prev.set(m,n)}
   }
 }
 let points=[]
 for(let i=best;i!==p;i=prev.get(i))points.unshift(coord(i))
 let result=[]
 while(points.length){
   let i=points.length-1
   for(;i>0;i--){
     let [u,v]=points[i],steps=Math.ceil(hypot(u-a,v-b)/.024),ok=true
     for(let j=1;j<=steps;j++)if(!free(a+(u-a)*j/steps,b+(v-b)*j/steps)){ok=false;break}
     if(ok)break
   }
   ;[a,b]=points[i];result.push([a,b]);points.splice(0,i+1)
 }
 return result
}
function message(value){
 clearTimeout(timer)
 hint.innerHTML=value
 hint.classList.remove('fade')
 timer=setTimeout(()=>hint.classList.add('fade'),6500)
}
function stand(){
 if(current===1){x=2.7;z=1.37}
 if(current===2)z=1.905
 if(current!==-1)goal=1.54
 current=-1
 buttons.forEach(b=>b.removeAttribute('aria-current'))
 hint.classList.add('fade')
 dirty=true
}
function change(i){
 current=i;route=[];cam=i===3?plan:eye;dirty=true;marker.visible=false
 buttons.forEach((b,j)=>b.setAttribute('aria-current',j===i))
 if(i===3){az=-.51;el=.855;zoom=1;message(touch?'Drag to orbit<i></i>Tap floor to enter':'Drag to orbit<i></i>Scroll to zoom<i></i>Click floor to enter')}
 else {
  ;[x,y,z,yaw,pitch]=presets[i];goal=y
  if(i===0&&innerWidth/innerHeight<.85)yaw=.855
  message(i? 'Drag to look<i></i>Select the floor to stand up':touch?'Drag to look<i></i>Tap floor to walk':'WASD to move<i></i>Drag to look<i></i>Click floor to walk')
 }
 updateCamera()
}
function updateCamera(){
 let aspect=innerWidth/innerHeight,overview=current===3
 let dx=sin(az),dz=cos(az)
 if(overview){
  let span=Math.max(6.69,6.34/aspect)/zoom
  plan.left=-span*aspect/2;plan.right=-plan.left;plan.top=span/2;plan.bottom=-plan.top
  plan.position.copy(center).add(vec(dx*cos(el),sin(el),dz*cos(el)).multiplyScalar(10))
  plan.lookAt(center);plan.updateProjectionMatrix()
 }else{
  eye.aspect=aspect;eye.fov=clamp(72-(aspect-1)*11,58,86)
  eye.position.set(x,y,z);eye.rotation.set(pitch,-yaw,0,'YXZ');eye.updateProjectionMatrix()
 }
 cam.updateMatrixWorld()
 for(let obj of room.children){
   obj.visible=!overview||!(['Ceiling','Landscape'].includes(obj.name)||
     obj.name==='Entry_wall'&&dx<-.05||obj.name==='Garden_wall'&&dx>.05||
     obj.name==='Desk_wall'&&dz<-.05||obj.name==='Sofa_wall'&&dz>.05)
   if(obj.name==='Task_chair'&&current===1)obj.visible=false
 }
}
function resize(){
 renderer.setPixelRatio(Math.min(2,devicePixelRatio,Math.sqrt(4.5e6/(innerWidth*innerHeight))))
 renderer.setSize(innerWidth,innerHeight,false);dirty=true
}
function point(e){
 ray.setFromCamera({x:e.clientX/innerWidth*2-1,y:1-e.clientY/innerHeight*2},cam)
 let p=ray.ray.intersectPlane(floor,vec())
 if(!p||p.x<0||p.z<0||p.x>4.11||p.z>3.02)return
 if(current!==3){
  const hit=vec()
  for(const obstacle of obstacles){
   if(ray.ray.intersectBox(obstacle,hit)&&hit.y>.003)return
  }
 }
 return p
}
function walk(e){
 let p=point(e)
 if(!p)return
 let entering=current===3
 if(entering){
  if(!free(p.x,p.z))return
  cam=eye;x=p.x;z=p.z;y=1.54;pitch=-.29;yaw=atan2(2.15-x,z-.69)
 }
 stand()
 if(!entering)route=path(x,z,p.x,p.z)
 marker.visible=false
}
function toggle(){
 lights=!lights;$('#lights').setAttribute('aria-pressed',lights)
 room.traverse(o=>{if(o.isMesh&&o.geometry.attributes._day){
   o.geometry.setAttribute('color',lights?o.userData.warm:o.geometry.attributes._day)
 }})
 dirty=true
}
function bind(){
 buttons.forEach((b,i)=>b.onclick=()=>change(i))
 $('#lights').onclick=toggle
 $('#help').onclick=()=>{keys.clear();dialog.showModal()}
 $('dialog button').onclick=()=>dialog.close()
 dialog.onclick=e=>{if(e.target===dialog)dialog.close()}
 if(!document.fullscreenEnabled)$('#full').style.display='none'
 $('#full').onclick=()=>document.fullscreenElement?document.exitFullscreen():document.documentElement.requestFullscreen()
 document.onfullscreenchange=()=>$('#full').setAttribute('aria-label',document.fullscreenElement?'Exit full screen':'Full screen')
 addEventListener('keydown',e=>{
   if(dialog.open||e.altKey||e.ctrlKey||e.metaKey)return
   const k=e.key.toLowerCase()
   if(e.repeat&&['1','2','3','4'].includes(k))return
   if('1234'.includes(k)&&!e.repeat){change(+k-1);return}
   if(k==='l'&&!e.repeat)toggle()
   if(k==='?')$('#help').click()
   if(k.startsWith('arrow')||['a','s','w','d','q','e'].includes(k)){
     e.preventDefault();keys.add(k);route=[];marker.visible=false
     if(current!==3&&!['arrowleft','arrowright'].includes(k))stand()
   }
 })
 addEventListener('keyup',e=>keys.delete(e.key.toLowerCase()))
 addEventListener('blur',()=>{keys.clear();drag=null})
 canvas.onpointerdown=e=>{
   if(!e.isPrimary||e.button!==0)return
   canvas.setPointerCapture(e.pointerId)
   drag={x:e.clientX,y:e.clientY,yaw,pitch,az,el,moved:false}
   marker.visible=false;dirty=true
 }
 canvas.onpointermove=e=>{
   if(!e.isPrimary)return
   if(drag){
     let a=e.clientX-drag.x,b=e.clientY-drag.y
     if(!drag.moved&&hypot(a,b)<4)return
     drag.moved=true
     let s=1.85/Math.min(innerWidth,innerHeight)
     if(current===3){az=drag.az-a*.006;el=clamp(drag.el+b*.006,.21,1.565)}
     else{yaw=drag.yaw-a*s;pitch=clamp(drag.pitch+b*s,-1.49,1.44)}
     hint.classList.add('fade')
   }else if(!touch){
     const p=point(e);marker.visible=!!p&&free(p.x,p.z)
     if(marker.visible)marker.position.set(p.x,.006,p.z)
   }
   dirty=true
 }
 canvas.onpointerup=e=>{if(e.isPrimary){if(drag&&!drag.moved)walk(e);drag=null}}
 canvas.onpointercancel=()=>drag=null
 canvas.onpointerleave=()=>{marker.visible=false;dirty=true}
 canvas.onwheel=e=>{
   e.preventDefault()
   if(current===3)zoom=clamp(zoom*Math.exp(-e.deltaY*.0015),.72,2.15)
   else {stand();route=path(x,z,x-sin(yaw)*e.deltaY*.003,z+cos(yaw)*e.deltaY*.003)}
   dirty=true
 }
 addEventListener('resize',resize)
}
function draw(t){
 let dt=Math.min(.045,(t-last)/1000);last=t
 const held=k=>+keys.has(k)
 if(keys.size||route.length||Math.abs(y-goal)>.0005){
   dirty=true
   const turn=held('arrowright')-held('arrowleft'),side=held('d')-held('a'),front=held('w')-held('s')+held('arrowup')-held('arrowdown')
   if(current===3){
     az+=(turn+side)*dt*1.35;el=clamp(el+front*dt,.21,1.565)
   }else{
     yaw+=turn*dt*1.7
     goal=clamp(goal+(held('e')-held('q'))*dt*.7,.84,1.94);y+=(goal-y)*Math.min(1,dt*10)
     if(route.length){
       const [a,b]=route[0],d=hypot(a-x,b-z),k=Math.min(1,dt*1.31/(d||1))
       x+=(a-x)*k;z+=(b-z)*k;if(k===1||d<.001)route.shift()
     }else{
       const step=1.22*dt/Math.max(1,hypot(side,front))
       let a=x+step*(side*cos(yaw)+front*sin(yaw)),b=z+step*(side*sin(yaw)-front*cos(yaw))
       if(free(a,z))x=a
       if(free(x,b))z=b
     }
   }
 }
 if(dirty){updateCamera();renderer.render(scene,cam);dirty=false}
 requestAnimationFrame(draw)
}
async function start(){
 renderer=new T.WebGLRenderer({canvas,antialias:true,alpha:true,powerPreference:'high-performance'})
 const bytes=Uint8Array.from(atob($('#data').textContent),c=>c.charCodeAt(0))
 $('#data').remove()
 const file=await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()
 room=(await new GLTFLoader().parseAsync(file,'')).scenes[1]
 room.traverse(o=>{
   if(!o.isMesh)return
   o.userData.warm=o.geometry.attributes.color
   const m=o.material
   if(m.map)m.map.anisotropy=Math.min(8,renderer.capabilities.getMaxAnisotropy())
   if(m.userData.kind==='constant'){
    o.material=new T.MeshBasicMaterial({color:m.color,map:m.map,vertexColors:true})
   }
 })
 scene.add(room,new T.AmbientLight(0xfffcfa,2.82))
 const sun=new T.DirectionalLight(0xd8eaff,.72);sun.position.set(4,2.1,1.6);scene.add(sun)
 const fill=new T.DirectionalLight(0xffebdc,.32);fill.position.set(-2,3,-2);scene.add(fill)
 resize();change(0);bind();draw(0)
 $('#loader').style.opacity=0;setTimeout(()=>$('#loader').remove(),400)
}
start().catch(e=>{console.error(e);$('#loader').className='error';$('#loader span').textContent='Unable to open the model. Try a current browser with WebGL 2 enabled. '+e.message})
