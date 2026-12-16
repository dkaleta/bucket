import {T,paint,trim,black,iron,steel,alum,oak,linen,bamboo,glow,H,add,warp,box,panel,round,ball,rod,cable,front,ring,surface,sin,cos,PI,Q,stone,wood,walnut,pale,coal,clay,bronze,zone,local,pot,books,legs,graphite,top,cream,glass,bottle,handle,fronts,beanbag,car} from './furnish.mjs'

// The black run continues into the hall. The recess and the two ovens
// face the induction hob across the aisle.
zone('Kitchen',()=>{
 local(0,8.925,0,()=>{
  zone('Cabinetry',()=>{
   fronts(1.81,.61,1,[2.52],graphite,null,.63)
   fronts(6.991,4.18,7,[2.52],graphite,null,.63)
   for(let y of [.91,1.465]){
    box(black,5.201,y,.012,.59,.546,.034,.012)
    box(glass,5.201,y-.043,.032,.53,.375,.012)
    handle(5.201,y+.153,.035,alum,.49)
    box('#6e98aa',5.201,y+.214,.032,.092,.032,.004)
    for(let s of [-1,1])round(steel,5.201+s*.212,y+.211,.037,.021,.022,front)
   }
   box(paint('#bca993','weave'),5.2,.973,.082,.281,.369,.021,.008)
  })
  fronts(3.508,2.78,4,[.344,.604,.901],graphite,null,.63)
  box(top,3.508,.915,-.315,2.79,.038,.682)
  zone('Upper units',()=>{
   box(stone,3.508,1.27,-.644,2.79,.69,.032)
   box(graphite,3.508,2.048,-.443,2.784,.949,.366)
   for(let i=0;i<5;i++)box(graphite,2.394+i*.557,2.048,-.239,.553,.942,.042)
   box(glow,3.508,1.568,-.369,2.74,.013,.024)
  })
  box(black,2.998,.936,-.286,.597,.009,.427,.004)
  box('#55595a',2.998,.941,-.286,.551,.008,.38)
  ring(alum,2.998,.949,-.287,.039,.006,front)
  cable(black,.015,[[3,.934,-.544],[3,1.234,-.544],[3,1.299,-.435],[3,1.235,-.32],[3,1.144,-.32]])
  for(let i=0;i<3;i++)bottle(3.29+i*.083,.935,-.526,.17+.06*sin(i*3.74),[coal,trim,clay][i])
  for(let i=0;i<5;i++)round(trim,2.399,.95+i*.024,-.323,.093,.028,null,.117)
  box(bamboo,3.935,.965,-.282,.686,.064,.576,.01)
  round(trim,4.521,.945,-.234,.145,.024,null,.164)
  round(cream,3.59,.996,-.367,.083,.125,null,.115)
  for(let i=0;i<4;i++)ball(i%2?clay:'#ee9b31',4.53+.065*sin(i*2),1.004,-.234+.067*cos(i*2),.086,.092,.086)
 })
 local(2.045,11.06,PI,()=>{
  box(coal,0,.052,0,3.79,.765,.104)
  box(trim,0,.498,0,3.964,.853,.914)
  for(let i=-1;i<2;i++)for(let j=0;j<3;j++){
   box(trim,1.307*i,.227+j*.276,.466,1.302,.269,.032)
   if(j===1||j===2&&i!==0)box(graphite,1.307*i,.348+j*.276,.484,1.299,.03,.008)
  }
  for(let i=-2;i<=2;i++)round(steel,i*.123,.796,.506,.034,.055,front)
  for(let i=0;i<5;i++)box(trim,(i-2)*.786,.5,-.464,.781,.839,.032)
  box(top,0,.939,0,4,.034,.995,.005)
  box(glass,0,.959,.092,.964,.009,.588)
  box(black,0,.966,.092,.161,.008,.52)
  for(let i=-4;i<=4;i++)box('#43464a',i*.015,.971,.092,.006,.003,.48)
  for(let x of [1.328,1.772]){
   box(black,x,1.16,.104,.283,.402,.255,.02)
   box(steel,x,1.241,.245,.242,.161,.063,.015)
   box(glass,x,1.257,.28,.142,.054,.011)
   round(iron,x,1.151,.256,.04,.05)
   box(black,x,.985,.248,.291,.051,.23,.012)
   round(steel,x,1.062,.282,.043,.104,null,.046)
   round('#635046',x,1.41,.132,.068,.103,null,.093)
   round(black,x,1.462,.132,.098,.014)
  }
  round(black,.976,.998,-.128,.109,.082,null,.157)
  for(let j=0;j<4;j++)cable('#f9c858',.022,[[.878,1.138,-.11+j*.03],[.96,1.063,-.11+j*.03],[1.113,1.076,-.11+j*.03]])
  pot(1.511,.957,-.218,.29,coal)
  for(let i=0;i<3;i++)box(i%2?wood:trim,-1.551,.968+.012*i,.067,.22,.012,.316,0,[0,.06*i,0])
 })
})
zone('Ceiling',()=>{
 for(let [x,z,len,angle,count] of [[3.5,9.62,3.44,0,5],[2.12,10.45,1.95,Q,3],[2.3,15.92,2.9,0,4],[7.03,9.55,3.48,0,4]]){
  local(x,z,angle,()=>{
   box(trim,0,H-.019,0,len,.038,.041)
   for(let i=0;i<count;i++){
    let u=(i/(count-1)-.5)*(len-.2)
    round(trim,u,2.437,0,.039,.151,[-.29,0,0])
    round(glow,u,2.363,.022,.033,.009,[-.29,0,0])
   }
  })
 }
})
const felt=paint('#616166','weave')
zone('Dining',()=>{
 local(2.302,12.815,0,()=>{
  for(let s of [-1,1]){
   for(let t of [-1,1])box(black,s*.828,.359,t*.392,.113,.716,.036)
   box(black,s*.828,.021,0,.113,.042,.82)
   for(let i of [-1,1])local(i*.567,s*.665,s===1?0:PI,()=>{
    for(let j of [-1,1]){
     for(let k of [-1,1])rod(iron,[.202*j,.024,.195*k],[.191*j,.434,.167*k],.009)
     rod(iron,[.202*j,.024,-.195],[.202*j,.024,.195],.009)
    }
    box(felt,0,.457,0,.461,.066,.459,.028)
    box(felt,0,.69,.202,.455,.472,.062,.03,[.123,0,0])
   })
  }
  for(let i=-2;i<=2;i++)box(wood,0,.742,i*.19,2.252,.082,.19,.002,null,.1,null,(x,y,z,nx,ny)=>[x*.44+.5,(Math.abs(ny)>.7?z+i*.19:y)*1.06+.5])
  for(let i of [-1,1])for(let s of [-1,1])round(paint('#ccac83','cane'),.563*s,.789,.247*i,.209,.009)
  ring('#36563c',0,.845,0,.166,.052,front)
  for(let j=0;j<19;j++){
   const x=.157*cos(j*.331),z=.157*sin(j*.331)
   if(!(j%5))round('#a22921',x,.942,z,.038,.146)
   else ball(j%2?bronze:'#a42e26',x,.892,z,.048,.048,.048)
  }
  zone('Ceiling',()=>{
   box(black,0,2.522,0,.44,.055,.098)
   for(let i of [-1,1])rod(iron,[.19*i,2.512,0],[.52*i,1.782,0],.003)
   box(black,0,1.752,0,1.475,.122,.069,.009)
   box(glow,0,1.689,0,1.4,.009,.04)
  })
 })
 local(.845,12.86,-Q,()=>{
  surface('#f3f1e8',0,.007,0,.773,.74)
  legs(.261,.274,.617,wood)
  box(trim,0,.63,0,.393,.061,.434,.03)
  box(trim,0,.809,.185,.411,.367,.05,.024,[.12,0,0])
  for(let s of [-1,1])box(trim,s*.189,.726,0,.038,.17,.367)
  box(trim,0,.828,-.212,.431,.039,.242,.017)
  box(wood,0,.349,-.172,.414,.028,.147)
 })
})
zone('Library',()=>local(5.335,15.642,-Q,()=>{
 const w=.818,d=.34
 for(let j=0;j<=6;j++)box(graphite,0,.101+j*.364,0,7*w,.02,d)
 for(let i=0;i<=7;i++)for(let t of [-1,1])box(black,(i-3.5)*w,1.149,t*.165,.014,2.298,.014)
 const arrangement=['odoboob','bdbopbo','odbbbob','bdpbpbd','oobbcpo','obpbbdo']
 for(let [j,row] of arrangement.entries())for(let [i,type] of [...row].entries()){
  let x=w*(i-3),y=.111+.364*j
  if(type==='o'||type==='c'){
   box(wood,x,y+.012,0,w-.017,.024,d)
   for(let k of [-1,1])box(wood,x+k*.388,y+.17,0,.02,.338,d)
   box(wood,x,y+.172,-.151,.784,.336,.024)
   if(type==='o')box(oak(i),x,y+.17,.156,.781,.333,.028)
   else car(x,y+.027,0,1.78,'#f77d21')
  }
  if(type==='p')pot(x,y,0,.289,coal)
  if(type==='d'){
   box(felt,x,y+.151,.012,.582,.301,.303,.01)
   ring(steel,x,y+.233,.166,.018,.004)
  }
  if(type==='b'){
   if((j+i)%3!==1)books(x-.129,y,.047,.434,10)
   for(let k=0;k<4+(j+i)%4;k++)box([coal,clay,pale,'#344861'][k%4],x+.213,y+.017+k*.034,.045,.244-.015*sin(k),.031,.176)
  }
 }
}))
zone('Lounge',()=>{
 surface(paint('#ffffff','stripes'),3.15,.011,15.92,2.52,3.54,.065)
 local(4.102,15.813,Q,()=>{
  const linen=paint('#efece4','weave')
  for(let x of [-1.57,0,1.57])for(let z of [-.357,.359])round(coal,x,.079,z,.037,.157)
  box(linen,0,.225,0,3.492,.248,1.024,.078)
  box(linen,0,.578,.414,3.49,.738,.263,.11)
  for(let x of [-1.65,1.65])box(linen,x,.414,0,.249,.627,1.03,.099)
  for(let i=-1;i<=1;i++){
   let x=i*1.019
   box(linen,x,.392,-.099,1.017,.204,.854,.094,null,.07,(u,y,v)=>[u,y+.005*sin(21*u)*sin(9*v),v])
   box(linen,x,.741,.15,1.019,.603,.304,.133,[.19,0,.018*i])
  }
  box(linen,1.014,.269,-.997,1.119,.343,1.11,.104)
  box(linen,1.014,.412,-.977,1.12,.176,1.135,.084)
  for(let s of [-1,1])round(coal,1.014+.47*s,.064,-1.379,.036,.128)
  for(let [x,z,r] of [[-1.28,-.056,-.41],[-.857,-.147,.26],[.503,-.107,-.32],[1.22,-.13,.37]])
   box(cream,x,.714,z,.508,.505,.213,.098,[.385,r,r*.44])
  // Throw folded over the arm nearest the garden.
  box(felt,-1.408,.773,.287,.61,.09,.532,.044,[0,.111,0])
  box(felt,-1.592,.626,-.001,.286,.357,.132,.063,[.15,.231,-.059])
  box(coal,1.651,.737,-.013,.301,.037,.395,.016)
  box(coal,1.791,.61,-.013,.029,.254,.395,.01)
  box('#3074ad',1.042,.522,-1.165,.373,.046,.258)
  for(let j=0;j<7;j++)box(['#ac2335','#ff8844','#edcc3e','#859834','#239d9c','#4a6db5','#79376e'][j],.895+.049*j,.557,-1.165,.044,.023,.215-j*.01)
 })
 for(let z of [15.414,16.744]){
  for(let x of [2.414,3.031])box(black,x,.185,z,.017,.352,.021)
  box(black,2.721,.024,z,.63,.018,.021)
 }
 box(wood,2.722,.377,16.079,.69,.059,1.436,.008)
 beanbag(3.393,18.077,1.134)
 local(.223,14.93,Q,()=>{
  box(coal,0,.143,0,2.448,.236,.42)
  for(let i of [-1,1])box(wood,.813*i,.141,.217,.826,.229,.024)
  box(wood,0,.271,0,2.506,.036,.468)
  box(wood,0,.024,0,2.506,.027,.461)
  box(glass,0,.149,.22,.441,.093,.017)
  box(black,0,.319,0,.82,.055,.276)
  box(black,0,.904,-.075,1.882,1.068,.064,.02)
  panel(paint('#191922','mirror',.2),0,.904,-.042,1.855,1.046)
  box(black,0,.342,.166,1.21,.098,.107,.026)
 })
 local(.719,16.342,-Q+.396,()=>{
  legs(.327,.3,.446,wood)
  box(felt,0,.427,0,.773,.183,.66,.082)
  box(felt,0,.587,.284,.792,.558,.17,.078,[.266,0,0])
  for(let s of [-1,1])box(felt,s*.358,.563,.054,.096,.27,.603,.047,[.25,0,0])
 })
})
zone('Fir',()=>local(.779,18.041,0,()=>{
 round(walnut,0,.366,0,.066,.72)
 round(coal,0,.1,0,.245,.2,null,.276)
 for(let i=0;i<13;i++){
  const r=.648-.044*i,y=.265+.138*i
  const g=new T.CylinderGeometry(.012,r,.45,65,4,1,true)
  warp(g,(x,h,z)=>{
   const a=Math.atan2(z,x),t=1+.101*sin(16*a+i)+.06*cos(24*a-2*i)
   return [x*t,h+.052*sin(16*a+i)+.029*cos(19*a),z*t]
  })
  add(paint(i%2?'#254631':'#31543a',null,.9,{double:true}),g,0,y+.224,0)
  for(let j=0;j<Math.ceil(r*38);j++){
   const a=j*2.39+i,l=r*(1.025+.132*sin(a*13))
   rod(j%3?'#32533b':'#426047',[sin(a)*r*.56,y+.153,cos(a)*r*.56],[sin(a)*l,y+.022+.075*cos(a*7),cos(a)*l],.075*r+.025,.003)
  }
  for(let j=0;j<Math.ceil(r*34);j++){
   let a=j*2.399+i*3.68
   const c=j%3===0?glow:j%3===1?bronze:'#a22328',d=j%3===0?.025:.063
   ball(c,sin(a)*r,y+.018+.051*sin(a*16+i),cos(a)*r,d,d,d)
  }
 }
}))
