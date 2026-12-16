import fs from 'node:fs'
import {gzipSync,gunzipSync} from 'node:zlib'
import {build} from 'esbuild'
import {validateBytes} from 'gltf-validator'
import sharp from 'sharp'
import assert from 'node:assert/strict'
const apartment=process.argv.includes('--apartment')
const out=apartment?'apartment-tour/dist/':'office-tour/dist/'
const source=apartment?'apartment':'src'
fs.mkdirSync(out,{recursive:true})
const glb=fs.readFileSync(apartment?'Apartment.glb':'Office.glb')
const end=20+glb.readUInt32LE(12)
const doc=JSON.parse(glb.toString('utf8',20,end))
const bin=glb.subarray(end+8)
const screen=doc.bufferViews[doc.images.find(i=>i.name==='display').bufferView]
const original=Buffer.from(bin.subarray(screen.byteOffset,screen.byteOffset+screen.byteLength))
// Replace the monitor image with a procedural sunset wallpaper for sharing.
const wallpaper=await sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="960" height="540">
<defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#465183"/><stop offset=".6" stop-color="#f8a790"/><stop offset="1" stop-color="#ffc994"/></linearGradient></defs>
<path fill="url(#sky)" d="M0 0h960v540H0z"/><circle cx="613" cy="277" r="77" fill="#ffead0"/>
<path fill="#805d78" d="M0 300L132 218 350 339 488 268 597 340 810 245 960 340V540H0Z"/>
<path fill="#483958" d="M0 259Q190 300 325 398L547 368 715 321 960 220V540H0Z"/>
<path fill="#1e203c" d="M0 349Q190 412 360 431T960 317V540H0Z"/></svg>`)).jpeg({quality:94}).toBuffer()
assert(wallpaper.length<=original.length)
bin.fill(0,screen.byteOffset,screen.byteOffset+screen.byteLength)
wallpaper.copy(bin,screen.byteOffset)
screen.byteLength=wallpaper.length
const removed=[original]
if(apartment){
 // Eliminate the real view through the window and unused photographic maps,
 // including the bytes after the end of each shorter replacement.
 const hills=await sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="1200">
 <defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#85b5d8"/><stop offset=".62" stop-color="#edf2f2"/></linearGradient></defs>
 <rect width="1600" height="1200" fill="url(#sky)"/>
 <path fill="#acbdc6" d="M0 680L179 604 244 638 491 521 526 535 608 488 756 585 813 564 947 646 1176 558 1294 617 1432 570 1600 680V1200H0Z"/>
 <path fill="#f3f5f6" d="M417 556L491 521 526 535 608 488 730 568 643 538 623 553 595 519 518 559 493 545Z"/>
 <path fill="#789691" d="M0 739Q229 561 490 654T975 682Q1308 551 1600 739V1200H0Z"/>
 <path fill="#567667" d="M0 809Q318 729 546 776T1024 741Q1250 683 1600 809V1200H0Z"/>
 <path fill="#a0af88" d="M0 848Q241 779 658 825T1256 822L1600 848V1200H0Z"/></svg>`)).jpeg({quality:91}).toBuffer()
 const blank=await sharp({create:{width:1,height:1,channels:3,background:'#ffffff'}}).jpeg().toBuffer()
 const used=new Set(doc.materials.flatMap(m=>{
   const t=m.pbrMetallicRoughness.baseColorTexture
   return t?[doc.textures[t.index].source]:[]
 }))
 for(const [i,image] of doc.images.entries()){
   if(used.has(i)&&image.name!=='hills')continue
   const view=doc.bufferViews[image.bufferView],offset=view.byteOffset
   const replacement=image.name==='hills'?hills:blank
   assert(replacement.length<=view.byteLength)
   removed.push(Buffer.from(bin.subarray(offset,offset+view.byteLength)))
   bin.fill(0,offset,offset+view.byteLength)
   replacement.copy(bin,offset)
   view.byteLength=replacement.length
 }
}
const json=Buffer.from(JSON.stringify(doc))
assert(json.length<=end-20)
glb.fill(32,20,end)
json.copy(glb,20)
for(const bytes of removed)assert(!glb.includes(bytes))
const {issues}=await validateBytes(glb)
assert.equal(issues.numErrors,0)
const packed=gzipSync(glb,{level:9})
assert(gunzipSync(packed).equals(glb))
const chunk=3*1024*1024,count=Math.ceil(packed.length/chunk)
for(let i=0;i<count;i++)fs.writeFileSync(out+'room-'+i+'.bin',packed.subarray(i*chunk,(i+1)*chunk))
const loader=`let done=0
 const chunks=await Promise.all(Array.from({length:${count}},async(_,i)=>{
  const res=await fetch('./room-'+i+'.bin')
  if(!res.ok)throw new Error('Model download failed.')
  const buf=await res.arrayBuffer()
  $('#loader span').textContent=++done===${count}?'Preparing room…':'Loading office… '+Math.round(100*done/${count})+'%'
  return buf
 }))
 const file=await new Response(new Blob(chunks).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()
 `
const src=fs.readFileSync(source+'/view.js','utf8').replace(/(?:const encoded=|const bytes=Uint8Array)[\s\S]*?(?=room=\(await new GLTFLoader)/,()=>apartment?loader.replace('Preparing room','Preparing apartment').replace('Loading office','Loading apartment'):loader)
assert(src.includes('Model download failed'))
const script=await build({stdin:{contents:src,resolveDir:process.cwd()+'/'+source},minify:true,bundle:true,write:false,target:'es2022'})
fs.writeFileSync(out+'viewer.js','/*! '+fs.readFileSync('node_modules/three/LICENSE','utf8')+' */\n'+script.outputFiles[0].text)
const html=fs.readFileSync(source+'/page.html','utf8').replace('<head>','<head>\n<meta name="robots" content="noindex,nofollow,noarchive">\n<meta name="referrer" content="no-referrer">\n<meta name="description" content="Take an interactive 3D walk through a 12.41 m² home office.">').replace(/<script id="data"[\s\S]*?<\/body>/,'<script src="./viewer.js"></script>\n</body>')
assert(!html.includes('MODEL_DATA')&&!html.includes('SCRIPT_CODE'))
fs.writeFileSync(out+'index.html',apartment?html.replace('a 12.41 m² home office','a furnished 141.40 m² apartment'):html)
fs.writeFileSync(out+'robots.txt','User-agent: *\nDisallow: /\n')
console.log('Verified GLB and removal of screen photo.',packed.length,'bytes')
