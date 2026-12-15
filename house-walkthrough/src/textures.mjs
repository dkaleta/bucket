// Project the photographed surfaces onto rectangular texture maps. Coordinates
// are measured on upright 787 x 1050 reference prints. Never embed HEIC metadata.
import sharp from "sharp"
import {execFileSync} from "node:child_process"
import fs from "node:fs"
export async function makeTextures() {
 const maps={}
 let current, data, width, height
 async function project(id,file,w,h,quad,mul=[1,1,1]) {
   if(file!==current){
     current=file
     let path='tmp/IMG_74'+file+'-tex.jpg'
     if(!fs.existsSync(path))execFileSync('sips',['-s','format','jpeg','-s','formatOptions','95','-Z','3700','IMG_74'+file+'.HEIC','--out',path])
     let raw=await sharp(path).rotate().removeAlpha().toColourspace('srgb').raw().toBuffer({resolveWithObject:true})
     data=raw.data; width=raw.info.width; height=raw.info.height
   }
   const [a,b,c,d,e,f,g,h0]=quad, dx=c-e,ex=g-e,dy=d-f,ey=h0-f,k=a-c+e-g,l=b-d+f-h0
   let p=(k*ey-l*ex)/(dx*ey-dy*ex),q=(l*dx-k*dy)/(dx*ey-dy*ex)
   const buf=Buffer.alloc(w*h*3)
   for(let j=0;j<h;j++)for(let i=0;i<w;i++){
     let u=i/w,v=j/h,s=1+p*u+q*v
     let x=Math.min(width-1,Math.max(0,Math.floor((a*(1-u-v)+c*u*(1+p)+g*v*(1+q))/s*width/787)))
     let y=Math.min(height-1,Math.max(0,Math.floor((b*(1-u-v)+d*u*(1+p)+h0*v*(1+q))/s*height/1050)))
     for(let t=0;t<3;t++)buf[(j*w+i)*3+t]=Math.min(255,data[(y*width+x)*3+t]*mul[t])
   }
   if(id==='knot'||id.startsWith('oak')){
     // Keep the variation in oak grain but give the flooring a uniform finish.
     const board=Buffer.alloc(buf.length)
     let avg=0
     for(let i=0;i<buf.length;i+=3)avg+=(buf[i]+2*buf[i+1]+buf[i+2])*.25
     avg/=w*h
     for(let i=0;i<buf.length;i+=3){
       const value=((buf[i]+2*buf[i+1]+buf[i+2])*.25-avg)*(id==='knot'?.71:.79)
       for(let j=0;j<3;j++)board[i+j]=Math.min(255,Math.max(0,[193,154,121][j]+value))
     }
     maps[id.replace('oak','board')]=await sharp(board,{raw:{width:w,height:h,channels:3}}).jpeg({quality:92}).toBuffer()
     if(id==='knot')return
   }
   maps[id]=await sharp(buf,{raw:{width:w,height:h,channels:3}}).jpeg({quality:93}).toBuffer()
 }
 await project('runner',34,820,1230,[237,198,516,199,504,601,258,606],[1.09,1.08,1.08])
 await project('station',40,1380,685,[360,209,782,226,769,414,362,415],[1.05,1.05,1.05])
 await project('display',36,854,500,[262,221,504,221,497,360,271,369])
 await project('hills',39,1950,2020,[1,35,642,35,642,706,1,706],[1.17,1.23,1.27])
 await project('lawn',38,1040,1130,[202,531,615,560,591,915,215,911],[1.1,1.11,1.16])
 await project('gravel',38,1150,172,[216,939,595,944,594,994,216,992])
 for (const [i,pts] of [
 [0,[283,340,355,340,357,535,297,535]],[1,[362,340,428,340,425,530,362,534]],
 [2,[442,342,503,343,500,526,439,529]],[3,[507,343,572,343,562,522,506,524]],
 [4,[298,544,355,543,356,716,293,722]],[5,[364,542,425,540,424,709,364,714]]
 ]) await project('oak'+i,32,240,655,pts,[1.09,1.11,1.13])
 await project('knot',32,920,140,[194,932,470,886,481,917,194,976],[1.15,1.14,1.06])
 let seed=1234
 function noise(){seed=(seed*16807)%2147483647;return seed/2147483647}
 for(let name of ['weave','check','cane','bamboo']){
   let size=512,B=Buffer.alloc(size*size*3)
   for(let i=0;i<size*size;i++){
     let x=i%size,y=Math.floor(i/size),r=noise()
     let val=210+60*(r-.5)+11*(Math.cos(x*3.14)+Math.sin(y*1.57)+Math.cos((x-y)*.39))
     if(name==='check')val*=.13+((x>>7)%2+(y>>7)%2)*.34
     if(name==='cane')val=(x%15<2||y%8<2?100:201)+r*32+Math.cos(y*.79)*16
     if(name==='bamboo')val=197+r*22+8*Math.sin(.28*y+.34*Math.cos(x*.023+y)) +8*Math.sin(1.6*y)+3*Math.sin(.09*y)+6*Math.sin(.05*x+y*2)
     for(let j=0;j<3;j++)B[3*i+j]=Math.min(255,val)
   }
   maps[name]=await sharp(B,{raw:{width:size,height:size,channels:3}}).jpeg({quality:95}).toBuffer()
 }
 return maps
}
