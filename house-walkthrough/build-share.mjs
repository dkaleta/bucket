import fs from 'node:fs'
import {gzipSync,gunzipSync} from 'node:zlib'
import {build} from 'esbuild'
import {validateBytes} from 'gltf-validator'
import sharp from 'sharp'
import assert from 'node:assert/strict'
const out='office-tour/dist/'
fs.mkdirSync(out,{recursive:true})
const glb=fs.readFileSync('Office.glb')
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
const json=Buffer.from(JSON.stringify(doc))
assert(json.length<=end-20)
glb.fill(32,20,end)
json.copy(glb,20)
assert(!glb.includes(original))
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
const src=fs.readFileSync('src/view.js','utf8').replace(/const bytes=Uint8Array[\s\S]*?(?=room=\(await new GLTFLoader)/,()=>loader)
assert(src.includes('Model download failed'))
const script=await build({stdin:{contents:src,resolveDir:process.cwd()},minify:true,bundle:true,write:false,target:'es2022'})
fs.writeFileSync(out+'viewer.js','/*! '+fs.readFileSync('node_modules/three/LICENSE','utf8')+' */\n'+script.outputFiles[0].text)
const html=fs.readFileSync('src/page.html','utf8').replace('<head>','<head>\n<meta name="robots" content="noindex,nofollow,noarchive">\n<meta name="referrer" content="no-referrer">\n<meta name="description" content="Take an interactive 3D walk through a 12.41 m² home office.">').replace(/<script id="data"[\s\S]*?<\/body>/,'<script src="./viewer.js"></script>\n</body>')
fs.writeFileSync(out+'index.html',html)
fs.writeFileSync(out+'robots.txt','User-agent: *\nDisallow: /\n')
console.log('Verified GLB and removal of screen photo.',packed.length,'bytes')
