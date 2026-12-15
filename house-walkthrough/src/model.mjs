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
 const g=new T.PlaneGeometry(w,h,Math.ceil(w/step),Math.ceil(h/step))
 add(m,g,x,y,z,[0,ry,0])
}
function round(m,x,y,z,r,h,rot=null,rt=r,segments=24){
 add(m,new T.CylinderGeometry(rt,r,h,segments,Math.ceil(h/.035)),x,y,z,rot)
}
function ball(m,x,y,z,w,h,d,rot=null){
 add(m,new T.SphereGeometry(1,24,16).scale(w/2,h/2,d/2),x,y,z,rot)
}
function rod(m,a,b,r,rt=r){
 const A=new V(...a),B=new V(...b),p=A.clone().lerp(B,.5),len=A.distanceTo(B)
 const q=new T.Quaternion().setFromUnitVectors(new V(0,1,0),B.sub(A).normalize())
 add(m,new T.CylinderGeometry(rt,r,len,12,Math.ceil(len/.035)).applyQuaternion(q),...p)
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
// Coordinates in metres, origin at the wardrobe corner.
group('Floor',0,0,0,0,()=>{
 box('#927762',W/2,-.067,D/2,W+.012,.125,D+.012,0,null,.15)
 const plank=W/21
 for(let j=0;j<21;j++){
  const split=.32+((j*137)%231)/100
  for(let k=0;k<2;k++){
   let length=k?D-split:split,a=k?split:0,i=(j*7+k*3)%6
   const knot=(j===2||j===8||j===15||j===19)&&length>1.3
   const m=paint(['#fbfafa','#fffafa','#f6f7fa','#efefef','#fdf8f6'][j%5],knot?'knot':'board'+i,.61)
   box(m,plank*(j+.5),-.009,a+length/2,plank-.0008,.018,length-.0009,0,null,.019,null,
    (x,y,z)=>{let u=(j%2?1:-1)*x/plank+.5,v=z/length+.5
      return knot?[j%2?v:1-v,j%3?u:1-u]:[.02+u*.44+.23*(j%3), v*length/1.76+.15*(j%2)]})
  }
 }
})
group('Ceiling',0,0,0,0,()=>{
 box(wall,W/2,H+.055,D/2,W,.11,D,0,null,.07)
 box('#ebebea',2.08,H-.016,1.5,1.18,.032,.31,.005)
 box('#fffcf2',2.08,H-.034,1.5,1.155,.005,.285)
 round(trim,1.62,H-.025,2.1,.058,.045)
})
group('Desk wall',0,0,0,0,()=>{
 box(wall,W/2,H/2,-.06,W,H,.12,0,null,.023)
 box(oak(),W/2,.029,.008,W,.058,.016,.002)
 box(black,.861,1.44,.023,.55,.822,.045,.004)
 panel(paint('#ffffff','runner'),.861,1.44,.046,.522,.794)
 ball(trim,.69,.981,.01,.024,.024,.018)
})
group('Sofa wall',0,0,D,PI,()=>{
 box(wall,-W/2,H/2,-.06,W,H,.12,0,null,.032)
 box(oak(),-W/2,.029,.008,W,.058,.016,.002)
 box('#3a3230',-2.51,1.546,.017,1.22,.608,.034,.002)
 panel(paint('#ffffff','station'),-2.51,1.546,.035,1.219,.607)
 ball(trim,-1.03,1.2,.01,.022,.022,.018)
})
group('Entry wall',0,0,D,PI/2,()=>{
 box(wall,D/2,H/2,-.065,D,H,.13,0,null,.03)
 box(wall,2.01,2.46,.049,2.02,.18,.1)
 box(oak(),.091,.028,.01,.182,.056,.02)
 box(oak(),2.055,.028,.01,1.93,.056,.02)
 box('#918577',.646,1.045,.007,.876,2.09,.013)
 box('#f9f8f1',.646,1.045,.024,.866,2.076,.023,.002)
 for(let x of [.195,1.097])box(trim,x,1.056,.026,.032,2.112,.054,.003)
 box(trim,.646,2.104,.026,.93,.032,.054,.003)
 for(let y of [.295,1.786])round(steel,.218,y,.058,.009,.058)
 for(let y of [.94,1.04])round(steel,1.001,y,.041,.027,.014,front)
 round(black,1.001,.94,.049,.008,.003,front)
 rod(steel,[1,1.04,.04],[1,1.04,.099],.011)
 rod(steel,[1,1.04,.099],[.87,1.04,.099],.011)
 for(let y of [.245,.315,1.11,1.2]){
  box(trim,1.242,y,.014,.078,.078,.027,.005)
  if(y!==1.11)round('#dbd9d4',1.242,y,.027,.026,.008,front)
 }
})
group('Garden wall',W,0,0,-PI/2,()=>{
 for(let [a,l] of [[0,1.14],[2.24,.78]]){
  box(wall,a+l/2,H/2,-.09,l,H,.18,0,null,.025)
  box(oak(),a+l/2,.028,.009,l,.056,.018,.002)
 }
 box(trim,1.69,2.40,-.09,1.10,.30,.18)
 box(trim,1.69,2.245,-.119,1.10,.035,.092)
 for(let x of [1.168,2.212])box(trim,x,1.127,-.117,.056,2.254,.111,.003)
 for(let x of [1.231,2.149])box('#f5f4ed',x,1.13,-.084,.078,2.24,.078,.003)
 for(let y of [.056,2.204])box(trim,1.69,y,-.084,.89,.091,.078,.004)
 for(let x of [1.275,2.105]) box('#383d40',x,1.13,-.09,.012,2.06,.023)
 for(let y of [.105,2.154]) box('#383d40',1.69,y,-.09,.84,.013,.023)
 box(steel,1.228,.965,-.04,.032,.108,.02,.005)
 rod(steel,[1.228,.98,-.04],[1.228,.98,.014],.014)
 rod(steel,[1.228,.98,.014],[1.228,.841,.014],.012)
 box(trim,1.091,1.101,.015,.045,.124,.03,.004)
 round(steel,1.091,1.101,.031,.013,.004,front)
})
group('Landscape',W,0,1.69,-PI/2,()=>{
 // The lawn, gravel and distant hillside sit at different depths.
 for(let i=-1;i<=1;i++){
   surface(lit('#ffffff','gravel'),i*1.7,-.02,-.31,1.7,.32,1)
   surface(lit('#ffffff','lawn'),i*6.6,-.021,-3.05,6.6,5.17,1)
   panel(lit('#ffffff','hills'),i*10,1.99,-5.62,10,6.6,0,1)
   panel(lit('#f8fbff'),i*10,11.27,-5.63,10,12,0,1)
 }
})
group('Wardrobes',0,0,D,PI/2,()=>{
 for(let j=0;j<2;j++){
   let x=1.808+j*.802
   box('#433225',x,.04,.203,.74,.08,.352)
   box(oak(j),x,1.005,.211,.795,1.95,.392,.004)
   box('#37271d',x,1.005,.41,.777,1.926,.01)
   for(let k=0;k<4;k++){
    let s=k%2?1:-1
    box(oak((j*2+k+(k<2?4:0))%6),x+s*.1945,k<2?.523:1.487,.421,.385,.958,.025,.0025,null,.023)
    if(k<2)box(black,x+s*.047,.998,.44,.085,.011,.025,.002)
   }
 }
 for(let y of [2.043,2.165]){
   box('#362e2a',2.716,y,.219,.534,.119,.356,.004)
   box('#241f1e',2.716,y+.048,.219,.544,.033,.366,.003)
 }
 box('#e7decf',1.814,2.004,.209,.59,.049,.297,.008)
 round(trim,1.326,.095,.152,.055,.19)
 round(glow,1.326,.777,.15,.011,1.37)
 round(black,1.386,1.615,.385,.02,.074,side)
 const plaid=paint('#8a8b92','check')
 function hang(x,y,z){return [x+.009*sin(z*55+y*3)+.011*cos(z*83),y+.015*cos(z*35),z+.025*sin(y*5)]}
 box(plaid,1.341,1.184,.352,.071,.809,.238,.03,[.115,0,0],.014,hang)
 box(plaid,1.289,1.20,.325,.061,.744,.103,.025,[-.195,0,.044],.013,hang)
 box(plaid,1.336,1.587,.367,.115,.129,.135,.015,[.34,.21,.23])
})
group('Standing desk',2.184,0,0,0,()=>{
 box('#22252a',0,.01,.365,.95,.02,.533,.009)
 box('#303237',0,.021,.365,.872,.01,.443,.004)
 for(let s of [-1,1]){
   let x=s*.775
   box(trim,x,.018,.438,.092,.032,.682,.013)
   box('#e4e6e8',x,.219,.42,.071,.39,.089,.006)
   box(trim,x,.552,.42,.062,.358,.078,.004)
   box(trim,x,.705,.422,.075,.05,.569,.006)
 }
 box('#edecec',0,.694,.421,1.583,.067,.083,.005)
 box(bamboo,0,.748,.441,1.83,.036,.802,.014,null,.014,
   (x,y,z)=>[x,y,z-.104*pow(Math.max(0,cos(Math.min(abs(x)*2.1,PI/2))),2)*Math.max(0,(z+.4)/.8)])
 box(black,.72,.707,.825,.228,.061,.037,.006,[-.24,0,0])
 for(let i=0;i<5;i++)box('#43464c',.657+i*.029,.706,.845,.019,.016,.005,.002)
 box(glow,0,.745,.038,1.81,.012,.007)
 for(let s of [-1,1])box(glow,s*.916,.746,.413,.004,.009,.728)
 box(black,.927,.69,.478,.032,.27,.374,.013,[0,0,-.17])
 box('#333239',.946,.68,.478,.019,.213,.31,.007,[0,0,-.17])
 for(let i=0;i<4;i++)box(black,.959,.62+i*.027,.478,.01,.014,.23)
 // Display and stand
 box(alum,0,.774,.267,.176,.015,.201,.006)
 box(alum,0,.925,.173,.155,.31,.017,.007)
 box(alum,0,1.103,.208,.626,.364,.029,.012)
 box('#101013',0,1.103,.225,.623,.362,.008,.003)
 panel(lit('#ffffff','display'),0,1.103,.23,.601,.338)
 box('#efeeeb',.01,.793,.32,.059,.022,.041,.01)
 round('#dedddb',-.029,.821,.245,.012,.079)
 round('#ac2720',-.029,.824,.245,.0125,.011)
 // Gold monitors with angled plinths, concentric drivers and tweeters.
 for(let s of [-1,1])group(null,s*.727,0,.195,-s*.44,()=>{
   box(black,0,.778,0,.136,.021,.158,.01)
   round(iron,0,.8,0,.034,.039)
   box(paint('#d9a64a',null,.42),0,.931,0,.16,.237,.184,.032,null,.012)
   round('#181718',0,.931,.092,.062,.009,front,.062,48)
   round('#c4bcb0',0,.931,.097,.05,.005,front,.05,48)
   for(let j=0;j<32;j++){
    let a=j*PI/16
    rod('#958b7e',[.017*cos(a),.931+.017*sin(a),.1],[.046*cos(a),.931+.046*sin(a),.1],.00064)
   }
   round('#6b5144',0,.931,.102,.018,.004,front)
   ball(iron,0,.931,.106,.021,.021,.01)
   box('#77542b',0,1.013,.093,.017,.004,.002)
   ball('#583b21',0,.85,.093,.005,.005,.003)
 })
 group(null,.044,.769,.542,-.026,()=>{
   box(steel,0,.003,0,.432,.011,.124,.005)
   for(let row=0;row<6;row++)for(let col=0;col<23;col++){
    if(row===5&&col>3&&col<=8)continue
    let space=row===5&&col===3
    box('#1c1c22',(col-11)*.0185+(space?.046:0),.011,(row-2.5)*.019,space?.109:.016,.005,.016,0)
    if(!space)box('#999999',(col-11)*.0185,.0136,(row-2.5)*.019,.003,.0002,.001)
   }
 })
 ball(iron,.366,.78,.565,.064,.039,.112,[0,.09,0])
 round('#494447',.386,.772,.36,.046,.01)
 const glass=paint('#cbdcea',null,.09,{alpha:.2})
 round(glass,.445,.829,.237,.038,.125,null,.042)
 ring('#d2d3d2',.445,.89,.237,.042,.0014,front)
 ring(steel,.445,.777,.237,.036,.002,front)
 box(black,-.703,.78,.45,.184,.027,.257,.008,[0,-.12,0])
 box('#eeece3',-.703,.796,.45,.158,.005,.234,.002,[0,-.12,0])
 group(null,-.474,.767,.596,.34,()=>{
   box('#faf9fd',0,.001,0,.269,.001,.207)
   for(let i=0;i<7;i++)box('#918b8e',-.044,.0018,-.076+i*.011,.104+.026*sin(i*25),.0004,.001)
 })
 rod(black,[-.847,.773,.53],[-.788,.773,.658],.005)
 rod(steel,[-.788,.773,.658],[-.782,.773,.669],.004,.001)
 box(iron,-.355,.773,.394,.095,.013,.081,.006)
 rod(iron,[-.355,.78,.411],[-.355,.862,.368],.008)
 round('#35383e',-.355,.868,.374,.032,.014,[1.22,0,0])
 for(let s of [-1,1])cable(black,.0028,[[s*.708,.922,.107],[s*.616,.837,.04],[s*.354,.775,.043],[s*.067,.777,.117],[s*.09,.972,.19]])
 cable(black,.0024,[[-.355,.778,.36],[-.191,.772,.389],[.082,.773,.428],[.207,.774,.409],[.272,.78,.323],[.251,.82,.22],[.115,.959,.2]])
 cable('#464541',.003,[[.114,.944,.205],[.197,.769,.021],[.413,.369,.069],[.907,.069,.083],[1.359,.036,.094]])
 round(paint('#827f7b',null,.74,{alpha:.48}),.613,.152,.245,.102,.302,null,.138)
 ring(steel,.613,.302,.245,.138,.003,front)
 for(let i=0;i<8;i++)box('#e4e1dc',.613+sin(2*i)*.057,.042+i*.016,.245+cos(i*4)*.053,.066,.059,.059,.014,[i,.5,i])
})
group('Task chair',2.155,0,1.23,-.145,()=>{
 for(let i=0;i<5;i++)group(null,0,0,0,i*PI*.4,()=>{
   rod(iron,[0,.17,0],[0,.102,.311],.031,.016)
   rod(iron,[0,.102,.31],[0,.052,.32],.015)
   for(let x of [-.015,.015])round(black,x,.035,.329,.034,.019,side)
 })
 round(iron,0,.269,0,.031,.237)
 round(steel,0,.32,0,.023,.174)
 box(iron,0,.405,.016,.276,.074,.318,.03)
 box(dark,0,.464,0,.486,.091,.474,.045,null,.014,(x,y,z)=>[x,y+.018*(x*x*15)-.033*pow((z-.024)*4,4),z])
 for(let s of [-1,1]){
   rod(iron,[s*.182,.386,.168],[s*.278,.665,.017],.023,.019)
   box(iron,s*.282,.686,-.013,.078,.041,.235,.019)
   cable(iron,.019,[[s*.087,.403,.02],[s*.167,.376,.267],[s*.219,.46,.306],[s*.208,.58,.245],back(s,.311)])
 }
 // The curved mesh back follows the lumbar support and flares at the shoulders.
 function back(u,v){
   return [u*(.235-.044*pow(sin(v*PI*1.15),4)-.016*pow(v,4)),.464+.63*v-.03*u*u*v**6,
     .302+.036*v-.099*pow(sin(v*PI*1.08+.345),2)-.059*u*u]
 }
 const net=new T.PlaneGeometry(2,1,44,55)
 warp(net,(x,y)=>back(x,y+.5))
 add(paint('#171922','net',.61,{double:true}),net,0,0,0)
 for(let u of [-1,1])cable(iron,.014,Array.from({length:14},(_,i)=>back(u,i/13)))
 for(let v of [0,.084,.996])cable(iron,v?.014:.023,Array.from({length:13},(_,i)=>back(i/6-1,v)))
})
group('Ladder shelves',W,0,.549,-PI/2,()=>{
 for(let x of [-.446,.446]){
   rod(iron,[x,.015,.022],[x,2.033,.022],.02)
   box(iron,x,1.016,.226,.048,2.063,.041,.004,[-.174,0,0])
   box(iron,x,.026,.22,.049,.043,.423,.004)
 }
 for(let [i,y] of [.217,.64,1.054,1.472].entries()){
   const d=.438-i*.066
   box(oak(i),0,y,d/2,.872,.027,d,.003)
   box(oak(1),0,y+.031,.026,.869,.071,.024,.002)
   box(iron,0,y-.023,d-.06,.902,.021,.022)
   for(let s of [-1,1]) box(iron,s*.428,y-.022,d*.49,.04,.019,d*.95)
   box(glow,0,y-.02,.041,.788,.006,.009)
 }
 for(let s of [-1,1]){
  box(paint('#d9b786','cane'),s*.208,.404,.22,.392,.34,.353,.011)
  box('#413534',s*.208,.578,.22,.397,.03,.365,.008)
 }
 box('#525350',-.191,.681,.191,.375,.047,.29,.02)
 box(trim,-.191,.729,.19,.382,.063,.293,.024)
 box('#c1a581',.112,.698,.222,.168,.088,.172,.003)
 box(trim,.112,.778,.218,.048,.095,.079,.011,[.38,.231,.5])
 round(paint('#b8b2a1',null,.2,{alpha:.46}),.299,.815,.203,.053,.324,null,.043)
 round(steel,.299,.974,.203,.047,.031)
 ring(steel,.299,.663,.203,.054,.004,front)
 box('#ada190',.202,1.204,.167,.278,.279,.018,.004,[-.149,0,0])
 box('#fbf5e6',.202,1.204,.177,.239,.246,.004,0,[-.149,0,0])
 for(let i=0;i<8;i++)box('#a89882',.202,1.159+i*.012,.187-i*.0018,.123-.021*cos(i),.002,.002)
 for(let i=0;i<3;i++)box(['#e4dfd8','#52505c','#e4ded0'][i],.343+i*.021,1.581,.115,.019,.193,.162,0,[0,0,.037])
 // Small motorcycle on display
 for(let x of [-.319,-.172]){
   ring(black,x,1.115,.178,.038,.011)
   round(steel,x,1.115,.178,.014,.026,front)
   for(let j=0;j<7;j++)rod(steel,[x,1.115,.179],[x+.037*cos(j*.9),1.115+.037*sin(j*.9),.18],.0016)
   rod(iron,[x,1.115,.178],[-.231,1.177,.178],.006)
 }
 box(black,-.232,1.15,.18,.072,.054,.05,.01)
 ball('#57412b',-.256,1.182,.18,.077,.036,.048)
 rod(steel,[-.317,1.116,.185],[-.281,1.219,.185],.004)
 box(black,-.194,1.18,.18,.068,.015,.052,.005)
 for(let x of [-.32,-.205])box(steel,x,1.188,.187,.041,.035,.038,.003,[0,0,-.32])
})
group('Sofa',2.52,0,2.55,0,()=>{
 for(let s of [-1,1]){
   for(let z of [-.332,.332])rod(oak(1),[s*1.126,.006,z],[s*1.109,.206,.93*z],.018,.032)
   box(linen,s*1.104,.356,0,.187,.382,.837,.026,null,.019)
 }
 box(linen,0,.344,.342,2.086,.389,.166,.037)
 box(linen,0,.289,-.041,2.03,.236,.743,.058,null,.018,(x,y,z)=>[x,y+.006*cos(x*9)+.005*sin(z*31+x*4),z])
 function soft(x,y,z){
   const u=abs(x)*2,v=abs(y)*4.47
   const crease=(.009*sin(x*49+y*4)+.007*sin(x*69-y*21))*v**4
   return [x*(1+.022*v*v),y*(.95+.086*u*u)+.009*cos(7*x),z*(1.34-.28*u*u-.26*v*v)+crease]
 }
 for(let s of [-1,1])box(linen,s*.505,.593,.171,.98,.44,.183,.053,[-.192,.042*s,-.033*s],.012,soft)
 function folds(x,y,z){
   return [x+.019*sin(y*32+z*24),y+.025*cos(x*32+z*14)+.008*sin(z*57-x*29),z+.025*sin(x*33+y*19)]
 }
 const blanket=paint('#fffdf6','weave')
 for(let i=0;i<3;i++)box(blanket,-.819,.464+i*.065,-.124+i*.023,.434-.054*i,.105,.367,.05,[-.17*i,.23*i,.056*i],.011,folds)
 box(linen,.908,.531,-.104,.26,.328,.374,.076,[.17,-.51,-.47],.011,folds)
 for(let i=0;i<3;i++)box(dark,.812+i*.069,.503+i*.063,-.107,.323,.126,.284,.054,[.025,.83*i,-.37],.009,folds)
 ball(dark,.471,.434,-.286,.084,.071,.089)
 cable(dark,.043,[[.961,.675,-.032],[.77,.573,-.096],[.717,.47,-.183],[.57,.442,-.24],[.472,.434,-.286]])
})
export const model=[...parts.values()].map(({category,m,meshes})=>({category,m,g:mergeGeometries(meshes)}))
