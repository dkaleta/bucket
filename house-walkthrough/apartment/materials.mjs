import sharp from 'sharp'
export async function textures(){
 const result={}
 const canvas=async(name,w,h,body)=>{
  result[name]=await sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}">${body}</svg>`)).jpeg({quality:91}).toBuffer()
 }
 for(let i=0;i<3;i++){
  const [a,b,c]=[['#bd6344','#233f3f','#dfac62'],['#9ba88f','#cc7c50','#2f4943'],['#e3b46e','#7c3930','#77785c']][i]
  await canvas('print'+i,550,750,`<rect width="550" height="750" fill="#faf2db"/><circle cx="${i===1?202:340}" cy="226" r="119" fill="${c}"/>
  <rect x="83" y="185" width="172" height="444" rx="86" fill="${a}"/>
  <path d="M68 565Q190 280 472 357L472 660H68Z" fill="${b}"/>
  <g fill="none" stroke="#fff3d4" stroke-width="4">${Array.from({length:11},(_,j)=>`<path d="M${149+17*j} 660V468q0 -${208-13*j} ${327-17*j} -${219-15*j}"/>`).join('')}</g>`)
 }
 let seed=21
 function rand(){return (seed=seed*16807%2147483647)/2147483647}
 for(let name of ['stone','grass','parquet','tweed','stripes','rust','runnerGrey','mirror','patchwork']){
  const width=name==='parquet'?1536:768
  const pix=Buffer.alloc(width*width*3)
  for(let i=0;i<width*width;i++){
   let x=i%width,y=Math.floor(i/width),value=0,rgb
   if(name==='stone'){
    value=(rand()-.5)*14+1.2*Math.sin((x+y)*.043)+1.2*Math.cos((y-x)*.019)
    rgb=[230,225,212]
   }else if(name==='grass'){
    value=(rand()-.5)*65+3*Math.sin(.014*x)*Math.sin(.034*y)+2*Math.cos(.034*x)
    rgb=[128,153,95]
   }else if(name==='mirror'){
    value=(x+y)*.031-21+(x+.4*y>527?11:0)+(x+.4*y>563?-11:0)
    rgb=[178,185,187]
   }else if(name==='runnerGrey'){
    const r=Math.hypot((x-384)*1.85,Math.min(y,767-y))
    value=(rand()-.5)*53+13*Math.cos(r*.41)
    rgb=[156,151,146]
   }else if(name==='patchwork'){
    rgb=[[199,52,43],[232,165,73],[35,103,112],[235,225,199],[103,141,111],[73,68,99]][(Math.floor(x/64)+Math.floor(y/192)*5)%6]
    value=(rand()-.5)*64
   }else if(['tweed','rust','stripes'].includes(name)){
    value=(rand()-.5)*87+12*Math.sin(x*2)-8*Math.sin(y*2)
    if(name==='stripes'&&Math.abs(Math.sin(.0982*x+.23*Math.cos(y*.037+x*.03)+.096*Math.sin(y*.092)))<.125)value-=151
    rgb=name==='rust'?[205,111,57]:[230,225,215]
   }else{
    const j=Math.floor(x/96),u=x%96,v=(y+Math.floor(j*297.13))%768
    let knot=Math.exp(-((u-42)**2*.008+(v-361)**2*.00075))*(j%3===0?1:0)
    const w=u+.92*Math.cos(y*.016+u*.02)+knot*13
    value=7*Math.sin(w*1.1+j)+4*Math.sin(w*.32)+5*Math.sin(w*3)+9*Math.sin(j*17)+4*Math.cos(Math.trunc((y+j*297)/768)*13+j*9)+25*(rand()-.5)-55*knot
    if(u===0||v===0)value-=64
    rgb=[184,148,114]
   }
   for(let c=0;c<3;c++)pix[i*3+c]=Math.max(0,Math.min(255,rgb[c]+value))
  }
  result[name]=await sharp(pix,{raw:{width,height:width,channels:3}}).jpeg({quality:91}).toBuffer()
 }
 return result
}
