import * as T from 'three'
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js'
import {rooms,grounds,solid,zone,free,obstacles,hall,terrace,passages} from './layout.mjs'
import {route} from './paths.mjs'
const $=s=>document.querySelector(s),canvas=$('#scene'),dialog=$('dialog'),buttons=[...document.querySelectorAll('nav button')],tooltip=$('#hover')
const {PI,sin,cos,hypot,atan2}=Math,vec=(...a)=>new T.Vector3(...a),clamp=T.MathUtils.clamp
const scene=new T.Scene(),eye=new T.PerspectiveCamera(65,1,.025,82),plan=new T.OrthographicCamera(-1,1,1,-1,.1,110)
const ray=new T.Raycaster(),floor=new T.Plane(vec(0,1,0),0),keys=new Set(),pointers=new Map(),touch=matchMedia('(pointer:coarse)').matches
let renderer,room,cam=plan,mode=0,outside=false,lights=true,dirty=true,span,zoom=1,az,el,cx,cz,ox,oz,x,z,yaw,pitch,walking=[],last=0,timer,drag,pinch,roomID=0,place=-1
const labels=[],items=[]
const strip=solid
const cap=new T.Group(),cut=new T.Plane(vec(0,-1,0),.82)
const capPaint=new T.MeshBasicMaterial({color:'#52544f'})
for(let [l,t,r,b] of strip){
 const top=new T.Mesh(new T.BoxGeometry(r-l,.028,b-t),capPaint)
 top.position.set((r+l)/2,.822,(t+b)/2);cap.add(top)
}
scene.add(cap)
const marker=new T.Mesh(new T.RingGeometry(.08,.097,42),new T.MeshBasicMaterial({color:'#ffffff',transparent:true,opacity:.93}))
marker.rotation.x=-PI/2;marker.visible=false;scene.add(marker)
const outline=[[-.37,10.26],[1.11,10.26],[1.11,4.73],[5.42,4.73],[5.42,-.38],[13.1,-.38],[13.1,10.72],[9.03,10.72],[9.03,12.69],[5.8,12.69],[5.8,19.17],[5.44,19.17],[5.44,22.04],[-1.57,22.04],[-1.57,10.26]]
function outlinePath(c,arr){
 c.beginPath()
 for(let [a,b] of arr)c.lineTo(a,b)
 c.closePath();c.fill()
}
function shadow(){
 let sheet=document.createElement('canvas');sheet.width=sheet.height=1280
 let c=sheet.getContext('2d');c.translate(640,640);c.scale(32,32);c.translate(-1,-10)
 c.fillStyle='#312515'
 for(const [blur,opacity] of [[22,.37],[7,.26]]){
   c.shadowColor='rgba(47,32,14,'+opacity+')'
   c.shadowBlur=blur;c.shadowOffsetX=3;c.shadowOffsetY=6
   if(outside)outlinePath(c,grounds)
   outlinePath(c,outline)
 }
 let map=new T.CanvasTexture(sheet);map.colorSpace=T.SRGBColorSpace
 const o=new T.Mesh(new T.PlaneGeometry(40,40),new T.MeshBasicMaterial({map,transparent:true,opacity:.87,depthWrite:false}))
 o.position.set(1,-.24,10);o.rotation.x=-PI/2;return o
}
const base=shadow();outside=true;const gardenShadow=shadow();outside=false;scene.add(base,gardenShadow)
const mini=$('#mini canvas'),ctx=mini.getContext('2d')
let miniCoords
function map(){
 let garden=zone(x,z)===11
 const s=garden?17:22,tx=garden?196:89,tz=garden?101:32
 miniCoords={s,tx,tz}
 ctx.setTransform(1,0,0,1,0,0);ctx.clearRect(0,0,432,534)
 ctx.translate(tx,tz);ctx.scale(s,s)
 ctx.fillStyle='#dee5d2';outlinePath(ctx,grounds)
 ctx.fillStyle='#eee6d9';outlinePath(ctx,outline)
 const area=zone(x,z)
 for(let [i,[,,rec]] of rooms.entries())if(rec&&area===i){
  const [a,b,u,v]=rec
  ctx.fillStyle='#bbd1bc';ctx.fillRect(a,b,u-a,v-b)
 }
 ctx.fillStyle='#4f554d'
 for(const [a,b,u,v] of solid)ctx.fillRect(a,b,Math.max(.14,u-a),Math.max(.14,v-b))
 ctx.translate(x,z);ctx.rotate(yaw)
 ctx.beginPath();ctx.moveTo(0,-.96);ctx.lineTo(.568,.612);ctx.lineTo(0,.362);ctx.lineTo(-.568,.612);ctx.closePath()
 ctx.strokeStyle='#fff';ctx.lineWidth=.21;ctx.stroke();ctx.fillStyle='#b84f28';ctx.fill()
}
function message(s){
 clearTimeout(timer);$('#hint').textContent=s;$('#hint').classList.remove('fade')
 timer=setTimeout(()=>$('#hint').classList.add('fade'),5500)
}
function list(on){
 $('#list').hidden=!on;$('#rooms').setAttribute('aria-expanded',on)
}
function status(){
 let i=mode===2?zone(x,z):-1
 if(i===place)return
 place=i
 $('.brand b').textContent=i===-1?'Apartment':rooms[i][0]
 let area=i===-1?'141.40':rooms[i][1]
 $('.brand span').hidden=!area;$('.brand span').textContent=area+' m²'
 items.forEach((b,j)=>b.classList.toggle('active',i===j))
}
function frame(reset=false){
 const vertical=innerWidth<innerHeight*.86
 if(reset){
  zoom=1;ox=oz=0
  az=mode===1?(vertical?0:PI/2):(vertical?-.16:1.168)
  el=mode===1?PI/2-.0001:1.085
 }
 let l=Infinity,r=-Infinity,t=Infinity,b=-Infinity
 for(const [a,c] of outside?[...outline,...grounds]:outline){
  const u=cos(az)*a-sin(az)*c,v=(sin(az)*a+cos(az)*c)*sin(el)
  l=Math.min(l,u);r=Math.max(r,u);t=Math.min(t,v);b=Math.max(b,v)
 }
 const u=(l+r)/2,v=(t+b)/2/sin(el)
 cx=cos(az)*u+sin(az)*v;cz=-sin(az)*u+cos(az)*v
 let margin=vertical?.91:.88,h=mode===1?.741:outside?.735:.808
 if(vertical)h=.734
 span=Math.max((r-l)*innerHeight/(innerWidth*margin),(b-t+1.07*cos(el))/h)
}
function change(m,i=roomID){
 mode=m;cam=m===2?eye:plan;dirty=true;walking=[];keys.clear();list(false)
 marker.visible=false;tooltip.hidden=true;$('#mini').hidden=m!==2;$('aside').hidden=m===2;$('#labels').hidden=m!==1
 $('#garden').hidden=m===2
 buttons.forEach((button,j)=>button.setAttribute('aria-current',m===j))
 if(m===2){
  roomID=i
  let [u,v,a,b]=rooms[i][3]
  x=u;z=v;yaw=atan2(a-u,v-b);pitch=[6,7,8,9].includes(i)?-.325:i===5?-.299:-.202
  message(touch?'Drag to look · Tap floor to walk':'WASD to move · Drag to look · Click floor to walk')
 }else{
  frame(true)
  message(m===1?'Select a room to step inside':touch?'Drag to orbit · Pinch to zoom · Tap to enter':'Drag to orbit · Scroll to zoom · Click a room to enter')
 }
 const overhead=m!==2
 base.visible=overhead&&!outside;gardenShadow.visible=overhead&&outside;cap.visible=overhead
 for(let child of room.children){
   const name=child.name
   child.visible=!overhead||!['Ceiling','Skyline'].includes(name)&&!(name==='Garden'&&!outside)
   if(['Art','Prints','Upper_units'].includes(name)&&overhead)child.visible=false
   if(['Cabinetry','Office_Wardrobes','Pantry','Laundry','Library'].includes(name))child.scale.y=overhead?.59:1
   const clipped=['Walls','Openings','Bathroom','WC','Hall_furniture'].includes(name)
   child.traverse(o=>{
    if(!o.isMesh)return
    if(clipped||o.userData.high){
      o.material.clippingPlanes=overhead?[cut]:null;o.material.needsUpdate=true
    }
   })
 }
 status();updateCamera()
}
function updateCamera(){
 let aspect=innerWidth/innerHeight
 if(mode!==2){
  const h=span/zoom
  plan.left=-h*aspect/2;plan.right=-plan.left;plan.top=h/2;plan.bottom=-plan.top
  const center=vec(cx+ox,mode===1?-.34:outside?-.71:-.54,cz+oz)
  plan.position.copy(center).add(vec(sin(az)*cos(el),sin(el),cos(az)*cos(el)).multiplyScalar(44))
  plan.lookAt(center);plan.updateProjectionMatrix();plan.updateMatrixWorld()
  if(mode===1){
   for(let [i,l] of labels.entries()){
    const [a,b]=rooms[i][4],v=vec(a,.1,b).project(plan)
    l.hidden=(i===11&&!outside)||((innerWidth<580||zoom<.79||outside)&&zoom<1.38&&[1,7,8,9].includes(i))
    l.style.left=(v.x+1)*innerWidth/2+'px';l.style.top=(1-v.y)*innerHeight/2+'px'
   }
  }
 }else{
  eye.aspect=aspect;eye.fov=clamp(77-(aspect-1)*11,62,88)
  eye.position.set(x,1.535,z);eye.rotation.set(pitch,-yaw,0,'YXZ');eye.updateProjectionMatrix();eye.updateMatrixWorld()
  status();map()
 }
}
function resize(){
 renderer.setPixelRatio(Math.min(2,Math.max(1.25,devicePixelRatio),Math.sqrt(4.5e6/(innerWidth*innerHeight))))
 renderer.setSize(innerWidth,innerHeight,false)
 if(mode!==2)frame(true)
 dirty=true
}
function cast(a,b){
 ray.setFromCamera({x:a/innerWidth*2-1,y:1-b/innerHeight*2},cam)
 return ray.ray.intersectPlane(floor,vec())
}
function target(e){
 let p=cast(e.clientX,e.clientY)
 if(!p)return
 let i=zone(p.x,p.z)
 if(i<0||mode!==2&&i===11&&!outside)return
 return [i,p.x,p.z]
}
function select(e){
 let dest=target(e);if(!dest)return
 const [i,a,b]=dest
 if(mode!==2){change(2,i);return}
 walking=route(x,z,a,b);marker.visible=false;dirty=true
}
function magnify(multiplier,a=innerWidth/2,b=innerHeight/2){
 const start=cast(a,b)
 zoom=clamp(zoom*multiplier,.58,4.5);updateCamera()
 const end=cast(a,b)
 if(start&&end){ox+=start.x-end.x;oz+=start.z-end.z}
 dirty=true
}
function toggle(){
 lights=!lights;$('#lights').setAttribute('aria-pressed',lights)
 room.traverse(o=>{if(o.isMesh&&o.geometry.attributes._day)o.geometry.setAttribute('color',lights?o.userData.warm:o.geometry.attributes._day)})
 dirty=true
}
function pair(){
 const [p,q]=[...pointers.values()]
 return [(p[0]+q[0])/2,(p[1]+q[1])/2,hypot(q[0]-p[0],q[1]-p[1])]
}
function pan(a,b){
 const s=span/(zoom*innerHeight)
 ox-=s*(cos(az)*a+sin(az)*b/sin(el));oz-=s*(-sin(az)*a+cos(az)*b/sin(el))
}
function bind(){
 for(let [i,[name,area]] of rooms.entries()){
  for(const [parent,arr] of [['#labels',labels],['#list',items]]){
   let b=document.createElement('button')
   b.innerHTML=name+(area?'<span>'+area+' m²</span>':'')
   b.onclick=()=>change(2,i);$(parent).appendChild(b);arr.push(b)
  }
 }
 buttons.forEach((b,i)=>b.onclick=()=>change(i))
 $('#rooms').onclick=()=>list($('#list').hidden)
 $('#garden').onclick=()=>{outside=!outside;$('#garden').setAttribute('aria-pressed',outside);change(mode)}
 $('#lights').onclick=toggle
 $('#plus').onclick=()=>magnify(1.27);$('#minus').onclick=()=>magnify(1/1.27);$('#reset').onclick=()=>change(mode)
 $('#help').onclick=()=>{keys.clear();dialog.showModal()}
 $('dialog button').onclick=()=>dialog.close()
 dialog.onclick=e=>{if(e.target===dialog)dialog.close()}
 if(!document.fullscreenEnabled)$('#full').hidden=true
 $('#full').onclick=()=>document.fullscreenElement?document.exitFullscreen():document.documentElement.requestFullscreen()
 mini.onclick=e=>{
  let {s,tx,tz}=miniCoords
  const i=zone((e.offsetX*432/mini.clientWidth-tx)/s,(e.offsetY*534/mini.clientHeight-tz)/s)
  if(i>=0)change(2,i)
 }
 addEventListener('keydown',e=>{
   if(dialog.open||e.altKey||e.ctrlKey||e.metaKey)return
   const k=e.key.toLowerCase()
   if(k==='escape')list(false)
   if(['1','2','3'].includes(k)&&!e.repeat){change(+k-1);return}
   if(k==='l'&&!e.repeat)toggle()
   if(k==='?')$('#help').click()
   if(k.startsWith('arrow')||['a','s','w','d'].includes(k)){
     e.preventDefault();if(mode===0&&['w','a','s','d'].includes(k))change(2)
     keys.add(k);walking=[];marker.visible=false;$('#hint').classList.add('fade')
   }
 })
 addEventListener('keyup',e=>keys.delete(e.key.toLowerCase()))
 addEventListener('blur',()=>{keys.clear();drag=null;pinch=null;pointers.clear()})
 addEventListener('pointerdown',e=>{if(!e.target.closest('#list,#rooms'))list(false)})
 canvas.oncontextmenu=e=>e.preventDefault()
 canvas.onpointerdown=e=>{
   canvas.setPointerCapture(e.pointerId);pointers.set(e.pointerId,[e.clientX,e.clientY])
   if(pointers.size>1){pinch=pair();drag=null;return}
   drag={x:e.clientX,y:e.clientY,yaw,pitch,az,el,ox,oz,move:mode===1||e.shiftKey||e.button===2,moved:false}
   marker.visible=false;tooltip.hidden=true;dirty=true
 }
 canvas.onpointermove=e=>{
   if(pointers.has(e.pointerId))pointers.set(e.pointerId,[e.clientX,e.clientY])
   if(pinch&&pointers.size>1&&mode!==2){
    let [a,b,d]=pair();pan(a-pinch[0],b-pinch[1]);magnify(d/Math.max(1,pinch[2]),a,b);pinch=[a,b,d];return
   }
   if(drag){
     let a=e.clientX-drag.x,b=e.clientY-drag.y
     if(!drag.moved&&hypot(a,b)<4)return
     drag.moved=true
     let s=1.86/Math.min(innerWidth,innerHeight)
     if(mode===2){yaw=drag.yaw-a*s;pitch=clamp(drag.pitch+b*s,-1.49,1.44)}
     else if(drag.move){ox=drag.ox;oz=drag.oz;pan(a,b)}
     else{az=drag.az-a*.006;el=clamp(drag.el+b*.006,.255,1.563);frame()}
     $('#hint').classList.add('fade')
   }else if(!touch){
     const dest=target(e)
     marker.visible=!!dest&&mode===2&&free(dest[1],dest[2])
     if(marker.visible)marker.position.set(dest[1],.022,dest[2])
     tooltip.hidden=!dest||mode!==0
     if(!tooltip.hidden){tooltip.textContent=rooms[dest[0]][0];tooltip.style.left=e.clientX+'px';tooltip.style.top=e.clientY-7+'px'}
   }
   dirty=true
 }
 canvas.onpointerup=e=>{
   pointers.delete(e.pointerId)
   if(drag&&!drag.moved)select(e)
   pinch=null;drag=null
 }
 canvas.onpointercancel=e=>{pointers.delete(e.pointerId);pinch=null;drag=null}
 canvas.onpointerleave=()=>{marker.visible=false;tooltip.hidden=true;dirty=true}
 canvas.onwheel=e=>{
   e.preventDefault()
   if(mode!==2)magnify(Math.exp(-e.deltaY*.00165),e.clientX,e.clientY)
   else walking=route(x,z,x-sin(yaw)*e.deltaY*.005,z+cos(yaw)*e.deltaY*.005)
   dirty=true
 }
 addEventListener('resize',resize)
}
function draw(t){
 let dt=Math.min(.06,(t-last)/1000);last=t
 const held=k=>+keys.has(k)
 if(keys.size||walking.length){
   dirty=true
   const turn=held('arrowright')-held('arrowleft'),side=held('d')-held('a'),front=held('w')-held('s')+held('arrowup')-held('arrowdown')
   if(mode===0){
     az+=(turn+side)*dt*1.35;el=clamp(el+front*dt,.25,1.565);frame()
   }else if(mode===1)pan(-(turn+side)*dt*300,front*dt*300)
   else{
     yaw+=turn*dt*1.85
     if(walking.length){
       const [a,b]=walking[0],d=hypot(a-x,b-z),k=Math.min(1,dt*1.84/(d||1))
       x+=(a-x)*k;z+=(b-z)*k;if(k===1||d<.001)walking.shift()
     }else{
       const step=1.79*dt/Math.max(1,hypot(side,front))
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
 renderer.localClippingEnabled=true
 const encoded=$('#data').textContent,chunks=[]
 for(let i=0;i<encoded.length;i+=131072){
  const s=atob(encoded.slice(i,i+131072)),arr=new Uint8Array(s.length)
  for(let j=0;j<s.length;j++)arr[j]=s.charCodeAt(j)
  chunks.push(arr)
 }
 $('#data').remove()
 const file=await new Response(new Blob(chunks).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()
 room=(await new GLTFLoader().parseAsync(file,'')).scenes[1]
 room.traverse(o=>{
   if(!o.isMesh)return
   o.userData.warm=o.geometry.attributes.color
   const m=o.material
   if(m.map)m.map.anisotropy=Math.min(8,renderer.capabilities.getMaxAnisotropy())
   if(m.userData.kind==='constant')o.material=new T.MeshBasicMaterial({color:m.color,map:m.map,vertexColors:true})
   o.userData.high=(o.geometry.boundingBox?.min.y||0)>1.21
 })
 scene.add(room,new T.AmbientLight(0xfffcfa,2.77))
 const sun=new T.DirectionalLight(0xe4f0ff,.56);sun.position.set(-4,3,1.6);scene.add(sun)
 const fill=new T.DirectionalLight(0xffebdc,.32);fill.position.set(2,3,-2);scene.add(fill)
 resize();bind();change(0);draw(0)
 $('#loader').style.opacity=0;setTimeout(()=>$('#loader').remove(),400)
}
start().catch(e=>{console.error(e);$('#loader').className='error';$('#loader span').textContent='Unable to open the model. Try a current browser with WebGL 2 enabled. '+e.message})
