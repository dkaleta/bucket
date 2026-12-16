import fs from 'node:fs'
import {gzipSync} from 'node:zlib'
import {execFileSync} from 'node:child_process'
import {build} from 'esbuild'
import {Color} from 'three'
import sharp from 'sharp'
import {makeTextures} from './src/textures.mjs'

const apartment=process.argv.includes('--apartment')
const base=apartment?'Apartment':'Office'
fs.mkdirSync('tmp',{recursive:true})
const bytes=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength)
const u32=(...a)=>bytes(new Uint32Array(a))
function bake(model){
 const p=[],n=[],faces=[]
 let nv=0,nt=0
 for(const part of model){
   const {g,m}=part
   part.start=nv
   p.push(bytes(g.attributes.position.array));n.push(bytes(g.attributes.normal.array))
   if(!m.alpha&&m.kind!=='constant'&&m.map!=='net'){
     let index=Uint32Array.from(g.index.array,i=>i+nv)
     faces.push(bytes(index));nt+=index.length/3
   }
   nv+=g.attributes.position.count
 }
 console.log('Lighting',nv,'vertices and',nt,'triangles')
 execFileSync('clang++',[...(apartment?['-DAPARTMENT']:[]),'-O3','-ffast-math','-std=c++17','src/light.cpp','-o','tmp/light'])
 const data=execFileSync('tmp/light',[process.env.SAMPLES||(apartment?'54':'152')],{input:Buffer.concat([u32(nv,nt),...p,...n,...faces]),maxBuffer:128*1024*1024})
 fs.writeFileSync('tmp/light.bin',data)
 return new Float32Array(data.buffer,data.byteOffset,nv*6)
}
async function serialize(model,light){
 const maps=await makeTextures()
 if(apartment)Object.assign(maps,await (await import('./apartment/materials.mjs')).textures())
 const net=Buffer.alloc(64*64*4,255)
 for(let i=0;i<4096;i++)if(i%64>17&&i%64<48&&(i>>6)>15&&(i>>6)<47)net[4*i+3]=0
 maps.net=await sharp(net,{raw:{width:64,height:64,channels:4}}).png().toBuffer()
 const doc={asset:{version:'2.0',generator:base},scene:0,scenes:[{name:'Open '+base,nodes:[]},{name:'Walkthrough',nodes:[]}],nodes:[],meshes:[],materials:[],textures:[],images:[],samplers:[{wrapS:33648,wrapT:33648,magFilter:9729,minFilter:9987}],accessors:[],bufferViews:[],buffers:[]}
 const chunks=[]
 let offset=0
 function view(buffer){
   let id=doc.bufferViews.push({buffer:0,byteOffset:offset,byteLength:buffer.length})-1
   let pad=(4-buffer.length%4)%4
   chunks.push(buffer,Buffer.alloc(pad));offset+=buffer.length+pad
   return id
 }
 function accessor(a,n,props={}){
   const componentType=a instanceof Uint8Array?5121:a instanceof Uint16Array?5123:a instanceof Uint32Array?5125:5126
   let data=bytes(a)
   const pad=componentType===5121&&n===3
   if(pad){
     data=Buffer.alloc(a.length/3*4)
     for(let i=0;i<a.length;i+=3){let j=i/3*4;data[j]=a[i];data[j+1]=a[i+1];data[j+2]=a[i+2]}
   }
   const bufferView=view(data)
   doc.bufferViews[bufferView].target=n===1?34963:34962
   if(pad)doc.bufferViews[bufferView].byteStride=4
   return doc.accessors.push({bufferView,componentType,count:a.length/n,type:n===1?'SCALAR':'VEC'+n,...props})-1
 }
 let tex={}
 for(let [name,buffer] of Object.entries(maps)){
   let source=doc.images.push({name,bufferView:view(buffer),mimeType:name==='net'?'image/png':'image/jpeg'})-1
   tex[name]={index:doc.textures.push({sampler:0,source})-1}
 }
 let names=new Map()
 for(const {category,g,m,start} of model){
   if(!names.has(category)){
     names.set(category,doc.meshes.push({name:category,primitives:[]})-1)
     const id=doc.nodes.push({name:category,mesh:names.get(category)})-1
     doc.scenes[1].nodes.push(id)
     if(!['Ceiling','Landscape','Skyline'].includes(category))doc.scenes[0].nodes.push(id)
   }
   let material={name:m.map||m.color,pbrMetallicRoughness:{baseColorFactor:[...new Color(m.color).toArray(),m.alpha||1],baseColorTexture:tex[m.map],metallicFactor:m.metal||0,roughnessFactor:m.rough},doubleSided:!!m.double}
   if(m.alpha)material.alphaMode='BLEND'
   if(m.map==='net')material.alphaMode='MASK'
   if(m.kind)material.extras={kind:m.kind}
   const {position,normal,uv}=g.attributes
   const c=new Uint8Array(position.count*3),day=new Uint8Array(c.length)
   for(let j=0;j<c.length;j++){
    const a=6*start+Math.floor(j/3)*6+j%3
    let fill=light[a],task=light[a+3]
    if(m.kind==='constant'){fill=1;task=0}
    if(m.kind==='lamp'){fill=.41;task=.59}
    day[j]=Math.min(255,Math.round(255*fill))
    c[j]=Math.min(255,Math.round(255*(fill+task)))
   }
   for(let j=0;j<uv.count;j++){
     let u=uv.getX(j),v=uv.getY(j)
     if(m.map==='net'){u*=41;v*=63}
     uv.setXY(j,u,1-v)
   }
   g.computeBoundingBox()
   let attributes={POSITION:accessor(position.array,3,{min:g.boundingBox.min.toArray(),max:g.boundingBox.max.toArray()}),NORMAL:accessor(normal.array,3),COLOR_0:accessor(c,3,{normalized:true}),_DAY:accessor(day,3,{normalized:true})}
   if(m.map)attributes.TEXCOORD_0=accessor(uv.array,2)
   doc.meshes[names.get(category)].primitives.push({attributes,indices:accessor(g.index.array,1),material:doc.materials.push(material)-1})
 }
 doc.buffers.push({byteLength:offset})
 let json=Buffer.from(JSON.stringify(doc));json=Buffer.concat([json,Buffer.alloc((4-json.length%4)%4,32)])
 fs.writeFileSync(base+'.glb',Buffer.concat([u32(0x46546c67,2,28+json.length+offset,json.length,0x4e4f534a),json,u32(offset,0x004e4942),...chunks]))
}
if(!process.argv.includes('--ui')){
 const {model}=await import(apartment?'./apartment/model.mjs':'./src/model.mjs')
 await serialize(model,bake(model))
 console.log(base+'.glb written')
}
if(fs.existsSync(apartment?'apartment/view.js':'src/view.js')){
 const bundle=await build({entryPoints:[apartment?'apartment/view.js':'src/view.js'],minify:true,bundle:true,write:false,target:'es2022'})
 const asset=gzipSync(fs.readFileSync(base+'.glb'),{level:6}).toString('base64')
 const page=fs.readFileSync(apartment?'apartment/page.html':'src/page.html','utf8').replace('<head>',()=>'<head><!-- '+fs.readFileSync('node_modules/three/LICENSE','utf8')+' -->').replace('MODEL_DATA',()=>asset).replace('SCRIPT_CODE',()=>bundle.outputFiles[0].text)
 fs.writeFileSync(base+'.html',page)
 console.log(base+'.html written')
}
