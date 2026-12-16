import {T,paint,trim,black,iron,steel,alum,oak,linen,bamboo,glow,add,warp,box,round,ball,rod,cable,front,surface,sin,cos,PI,Q,wood,walnut,flax,moss,pale,coal,zone,local,books,graphite,cream,glass,mirror,fronts,beanbag,car} from './furnish.mjs'

function duvet(x,z,w,d,y,mat,drop){
 // Gather the fabric at the foot and over both sides of the mattress.
 const g=new T.PlaneGeometry(w,d,70,69).rotateX(-Q)
 warp(g,(u,v,t)=>{
  const side=Math.max(0,Math.abs(u)-w*.385),end=Math.max(0,t-d*.361)
  const fold=.015*sin(11*u+cos(7*t))+.006*cos(24*t+sin(9*u)*2)+.003*cos(53*u+9*t)+.008*sin(19*(u-t))
  const fall=Math.hypot(side,end)
  return [u-Math.sign(u)*side*.69+fold*.23,fold-drop*fall**1.34+.035*cos(5*u),t-end*.66+.018*cos(8*u)]
 })
 const uv=g.attributes.uv
 for(let i=0;i<uv.count;i++)uv.setXY(i,uv.getX(i)*w*2.7,uv.getY(i)*d*2.7)
 add({...mat,double:true},g,x,y,z)
}
zone('Main bedroom',()=>{
 zone('Cabinetry',()=>local(9.543,2.5,Q,()=>{
  fronts(0,4.91,8,[2.474],'#faf9f5',null,.581)
  for(let i of [-3,-1,1,3])box(trim,i*.614,1.09,.016,.018,1.49,.032)
 }))
 const taupe=paint('#9e9082','tweed'),sand=paint('#d7cdbb','weave')
 local(11.733,2.251,-Q,()=>{
  box(taupe,0,.192,.031,1.995,.355,2.088,.094)
  box(taupe,0,.577,-.976,2.064,1.127,.179,.088,[-.048,0,0])
  box(cream,0,.41,.097,1.868,.239,1.97,.108)
  for(let s of [-1,1]){
   box(cream,s*.446,.619,-.606,.872,.191,.514,.089,[.326,0,.03])
   box(sand,s*.433,.694,-.554,.822,.241,.496,.118,[.35,s*.054,s*.04])
  }
  duvet(0,.388,2.414,1.854,.636,sand,1.76)
  box(flax,-.476,.807,-.329,.603,.134,.153,.066,[0,.03,0])
  for(let s of [-1,1]){
   local(1.377*s,-.744,0,()=>{
    box(walnut,0,.055,0,.484,.084,.398)
    box(wood,0,.293,0,.584,.433,.487,.034)
    for(let i of [0,1])box(oak(i),0,.193+i*.207,.238,.554,.202,.03,.015)
    box(coal,0,.289,.255,.164,.013,.01)
    cable(trim,.008,[[-.323*s,.825,-.311],[-.264*s,1.137,-.296],[-.255*s,1.11,-.15]])
    ball(trim,-.255*s,1.099,-.145,.052,.04,.098)
    ball(glow,-.255*s,1.081,-.145,.044,.018,.07)
    box(coal,.092*s,.524,-.042,.131,.026,.172,0,[0,.218,0])
    box(trim,-.123*s,.584,-.059,.157,.148,.046,.015,[-.216,0,0])
    box(black,-.123*s,.591,-.028,.137,.107,.008,0,[-.216,0,0])
   })
  }
 })
 local(12.556,.303,-Q+.113,()=>{
  for(let i of [0,1]){
   const w=.265-i*.034,h=1.592-i*.034
   const outline=new T.Shape()
   outline.moveTo(-w,.09);outline.lineTo(-w,h)
   outline.bezierCurveTo(-w,h+.241,w,h+.241,w,h);outline.lineTo(w,.09)
   outline.quadraticCurveTo(w,.027,w-.072,.027);outline.lineTo(-w+.072,.027)
   outline.quadraticCurveTo(-w,.027,-w,.09)
   const g=new T.ExtrudeGeometry(outline,{depth:i?.006:.041,bevelEnabled:false})
   const {position:p,uv}=g.attributes
   for(let j=0;j<p.count;j++)uv.setXY(j,p.getX(j)/.55+.5,p.getY(j)/1.8)
   add(i?mirror:wood,g,0,i*.022,.159+i*.044,[-.136,0,0])
  }
 })
 box(wood,12.598,.222,4.191,.41,.44,.442,.019)
 box(walnut,12.598,.441,4.191,.409,.022,.437)
 local(11.531,4.559,PI,()=>{
  box(bamboo,0,.763,0,1.586,.039,.792,.009)
  for(let s of [-1,1]){
   box(trim,s*.674,.381,0,.079,.724,.089)
   box(trim,s*.674,.027,0,.084,.048,.695)
  }
  box(steel,0,.81,-.18,.226,.041,.217)
  box(alum,0,.952,-.241,.062,.28,.05)
  box(black,0,1.129,-.201,.624,.37,.036,.014)
  box(glass,0,1.129,-.181,.604,.351,.006)
  box(trim,0,.796,.117,.39,.021,.131,.008)
  for(let j=0;j<5;j++)box(alum,0,.807,.068+j*.024,.37,.002,.003)
  ball(trim,.321,.804,.111,.066,.04,.109)
  round('#29413c',.419,.904,-.073,.043,.245,null,.054)
  round(coal,.419,1.028,-.073,.055,.014)
  round(steel,.658,.862,-.113,.036,.152)
  round(trim,.658,.969,-.113,.081,.107,null,.053)
  box(coal,.072,.272,-.367,.693,.502,.031,.013)
  local(-.159,.619,.13,()=>{
   for(let j=0;j<5;j++){
    const a=PI*.4*j,x=.314*sin(a),z=.314*cos(a)
    rod(black,[0,.184,0],[x,.078,z],.024,.017)
    ball(black,x,.045,z,.069,.089,.069)
   }
   round(iron,0,.285,0,.042,.326)
   box(paint('#27282b','weave'),0,.467,0,.511,.106,.484,.051)
   const pts=[[-.184,.432,.199],[-.251,.77,.24],[-.224,.971,.274],[.224,.971,.274],[.251,.77,.24],[.184,.432,.199]]
   cable(black,.022,pts,true)
   for(let j=-13;j<=13;j++)rod(black,[j*.014,.46,.203],[j*.017,.981,.268],.005)
   for(let s of [-1,1]){
    box(black,s*.249,.536,.06,.021,.237,.04)
    box(black,s*.249,.656,0,.067,.041,.245,.017)
   }
  })
 })
})
function teddy(x,y,z,s){
 const fur=paint('#bd956a','tweed')
 local(x,z,0,()=>{
  ball(fur,0,y+.105*s,0,.183*s,.199*s,.131*s)
  ball(fur,0,y+.241*s,0,.164*s,.154*s,.142*s)
  ball(cream,0,y+.221*s,.061*s,.082*s,.069*s,.044*s)
  ball(black,0,y+.227*s,.085*s,.021*s,.014*s,.014*s)
  for(let j of [-1,1]){
   ball(fur,j*.068*s,y+.294*s,0,.068*s,.073*s,.05*s)
   ball(black,j*.034*s,y+.257*s,.067*s,.015*s,.016*s,.016*s)
   ball(fur,j*.076*s,y+.054*s,.053*s,.08*s,.08*s,.112*s)
  }
 })
}
zone('Nursery',()=>{
 surface(paint('#ffffff','rust'),7.257,.013,2.284,1.756,2.269,.055)
 local(7.021,.534,0,()=>{
  box(trim,0,.093,0,2.054,.185,.969)
  box(cream,0,.211,0,1.971,.173,.916,.054)
  for(let s of [-1,1]){
   box(trim,1.013*s,.279,0,.038,.472,.972)
   const z=.477*s,len=s===1?.73:2.027,x=s===1?-.639:0
   box(trim,x,.486,z,len,.045,.042)
   for(let j=0;j<Math.floor(len/.126);j++)box(trim,x-len/2+.065+j*.127,.325,z,.033,.315,.026)
  }
  box(moss,-.671,.354,-.116,.418,.143,.708,.07)
  duvet(.169,.146,1.679,1.054,.376,paint('#afa074','tweed'),1.03)
  teddy(.677,.373,-.265,.75)
 })
 local(8.42,.823,-Q,()=>{
  box(trim,0,.112,0,1.47,.202,.711)
  box(cream,0,.347,0,1.412,.275,.659,.071)
  for(let i of [-1,1]){
   if(i===-1)box(trim,i*.716,.456,0,.036,.911,.72)
   else{
    box(trim,.716,.217,0,.036,.434,.72)
    box(trim,.716,.891,0,.038,.044,.72)
    for(let k=-4;k<=4;k++)box(wood,.716,.648,.069*k,.022,.472,.025)
   }
   box(trim,0,.892,i*.344,1.454,.044,.035)
   for(let j=-9;j<=9;j++)box(wood,j*.072,.56,i*.343,.021,.651,.019)
  }
  box(pale,0,.209,.361,1.374,.306,.02)
 })
 local(8.176,2.059,-Q,()=>{
  fronts(0,.962,1,[.328,.574],trim,null,.596)
  for(let k of [-1,1]){
   box(trim,.464*k,.553,-.301,.034,1.088,.606)
   for(let j of [.213,.455])round(wood,.267*k,j,.023,.024,.047,front)
  }
  for(let h of [.592,.855])box(trim,0,h,-.296,.902,.033,.593)
  for(let i=0;i<3;i++)box(i%2?linen:cream,0,.639+i*.066,-.247,.416,.069,.444,.03)
  round(wood,.297,.958,-.294,.096,.158)
  box(pale,-.092,.928,-.236,.237,.119,.237,.017)
 })
 for(let [x,z,a,w,h] of [[6.009,1.642,Q,1.281,.698],[8.576,3.669,-Q,1.037,.901]]){
  local(x,z,a,()=>{
   for(let j of [0,.5,1])box(trim,0,.028+j*h,0,w,.034,.397)
   for(let j of [-1,0,1])box(trim,j*(w/2-.016),h*.5,0,.032,h,.391)
   books(w*.241,.051,.056,.387,11)
   books(-w*.241,h/2+.046,.05,.41,12)
   for(let k of [-1,1]){
    let y=k>0?h*.5+.047:.048
    box(cream,k*w*.241,y+.129,0,w*.43,.257,.367,.022)
    box(wood,k*w*.241,y+.198,.187,.117,.038,.018)
   }
   teddy(-.312,h+.045,.051,.96)
   car(.108,h+.046,.024,.862,'#eb9022')
  })
 }
 beanbag(8.132,2.99,.935)
 box(paint('#ffffff','patchwork'),8.205,.426,3.11,.501,.334,.129,.054,[.629,-.356,.169])
 zone('Cabinetry',()=>local(8.417,4.354,PI,()=>{
  fronts(0,.724,2,[1.961,2.475],trim,null,.567)
  for(let s of [-1,1])box(wood,s*.054,1.071,.009,.021,.142,.037)
 }))
 local(6.014,4.212,Q,()=>{
  for(let k of [-1,1]){
   box(graphite,k*.654,.417,0,.047,.834,.402)
   box(black,k*.654,.025,.021,.066,.049,.46)
  }
  box(black,0,.533,-.14,1.347,.539,.061)
  box(black,0,.669,0,1.336,.116,.391)
  box(graphite,0,.792,-.074,1.346,.122,.254)
  for(let j=0;j<52;j++){
   let x=(j-25.5)*.024
   box(trim,x,.74,.134,.0225,.024,.17)
   if(![1,4].includes(j%7)&&j<51)box(black,x+.012,.764,.101,.012,.027,.101)
  }
  box(coal,0,.979,-.09,.61,.279,.023,0,[-.218,0,0])
  for(let j of [-1,1])box(cream,.12*j,.988,-.062,.232,.262,.011,0,[-.218,0,0])
  for(let i of [-1,1])for(let j of [-1,1])box(coal,i*.231,.227,j*.126+.503,.033,.45,.033)
  box(black,0,.466,.503,.554,.061,.344,.029)
  teddy(-.494,.856,-.087,.864)
  ball(glow,.495,.921,-.092,.173,.118,.173)
 })
 round(black,6.648,.016,4.788,.124,.031)
 round(black,6.648,.619,4.788,.013,1.238)
 rod(black,[6.648,1.228,4.788],[6.423,1.455,4.788],.013)
 round(black,6.423,1.384,4.788,.119,.172,[0,0,-.685],.047)
 round(glow,6.366,1.316,4.788,.105,.006,[0,0,-.685])
 car(8.049,.009,3.726,1.147,'#ea4728')
})
