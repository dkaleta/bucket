import fs from 'node:fs'
import assert from 'node:assert/strict'
import {pathToFileURL} from 'node:url'
import validator from 'gltf-validator'
import {chromium} from 'playwright'
import {rooms,free,zone} from './layout.mjs'
import {line,route} from './paths.mjs'
const {issues}=await validator.validateBytes(fs.readFileSync('Apartment.glb'))
assert.equal(issues.numErrors+issues.numWarnings,0,JSON.stringify(issues.messages))
for(let [i,[name,,,[x,z]]] of rooms.entries()){
 assert(free(x,z),name)
 assert.equal(zone(x,z),i,name)
 for(let [other,,,[u,v]] of rooms){
  let a=x,b=z
  for(let [l,m] of route(x,z,u,v)){
   assert(line(a,b,l,m));a=l;b=m
  }
  assert(Math.hypot(u-a,v-b)<.04,name+' to '+other)
 }
}
console.log('GLB passed validation. Every room connects to every other room.')
const browser=await chromium.launch({channel:'chrome',args:['--enable-unsafe-swiftshader']})
try {
 const page=await browser.newPage({viewport:{width:1360,height:875},offline:true})
 const problems=[]
 page.on('pageerror',err=>problems.push(err.message))
 page.on('request',req=>{if(/^https?:/.test(req.url()))problems.push(req.url())})
 await page.goto(pathToFileURL('Apartment.html').href)
 await page.locator('#loader').waitFor({state:'detached',timeout:20000})
 const active=()=>page.locator('nav [aria-current=true]').allTextContents()
 assert.deepEqual(await active(),['3D view'])
 await page.locator('#plus').click()
 await page.locator('#reset').click()
 await page.locator('#garden').click()
 assert.equal(await page.locator('#garden').getAttribute('aria-pressed'),'true')
 await page.locator('#garden').click()
 await page.keyboard.press('2')
 assert.deepEqual(await active(),['Floor plan'])
 await page.locator('#labels button').nth(3).click()
 assert.deepEqual(await active(),['Walk'])
 assert.equal(await page.locator('.brand b').textContent(),'Office')
 await page.keyboard.down('w');await page.waitForTimeout(380);await page.keyboard.up('w')
 await page.mouse.move(640,350);await page.mouse.down();await page.mouse.move(520,305);await page.mouse.up()
 for(const [i,[name]] of rooms.entries()){
  await page.locator('#rooms').click()
  await page.locator('#list button').nth(i).click()
  assert.equal(await page.locator('.brand b').textContent(),name)
 }
 await page.locator('#lights').click()
 assert.equal(await page.locator('#lights').getAttribute('aria-pressed'),'false')
 await page.keyboard.press('1')
 await page.setViewportSize({width:390,height:844})
 await page.getByRole('button',{name:'Floor plan',exact:true}).click()
 await page.locator('#labels button').nth(4).click()
 assert.equal(await page.locator('.brand b').textContent(),'Main bedroom')
 assert.deepEqual(problems,[])
 console.log('Offline navigation, presets, garden view, lighting and narrow layout passed')
}finally{await browser.close()}
