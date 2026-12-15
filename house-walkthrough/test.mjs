import fs from 'node:fs'
import assert from 'node:assert/strict'
import {pathToFileURL} from 'node:url'
import validator from 'gltf-validator'
import {chromium} from 'playwright'

const data=fs.readFileSync('Office.glb')
const {issues}=await validator.validateBytes(new Uint8Array(data))
assert.equal(issues.numErrors+issues.numWarnings,0,JSON.stringify(issues.messages))
console.log('GLB passed validation')
const browser=await chromium.launch({channel:'chrome',args:['--enable-unsafe-swiftshader']})
try {
 const page=await browser.newPage({viewport:{width:1350,height:850},offline:true})
 const problems=[]
 page.on('pageerror',err=>problems.push(err.message))
 page.on('request',req=>{if(/^https?:/.test(req.url()))problems.push(req.url())})
 await page.goto(pathToFileURL('Office.html').href)
 await page.locator('#loader').waitFor({state:'detached',timeout:15000})
 const active=()=>page.locator('nav [aria-current=true]').allTextContents()
 assert.deepEqual(await active(),['Entry'])
 await page.mouse.click(850,575)
 await page.waitForTimeout(500)
 assert.deepEqual(await active(),[])
 for(const [k,name] of Object.entries({1:'Entry',2:'Desk',3:'Sofa',4:'Overview'})){
   await page.keyboard.press(k)
   assert.deepEqual(await active(),[name])
 }
 await page.mouse.move(600,340)
 await page.mouse.down()
 await page.mouse.move(810,265)
 await page.mouse.up()
 await page.locator('#lights').click()
 assert.equal(await page.locator('#lights').getAttribute('aria-pressed'),'false')
 await page.locator('#help').click()
 assert(await page.locator('dialog').isVisible())
 await page.keyboard.press('Escape')
 await page.keyboard.press('1')
 await page.keyboard.down('w')
 await page.waitForTimeout(300)
 await page.keyboard.up('w')
 assert.deepEqual(await active(),[])
 await page.setViewportSize({width:390,height:844})
 await page.getByRole('button',{name:'Sofa'}).click()
 assert.deepEqual(await active(),['Sofa'])
 assert.deepEqual(problems,[])
 console.log('Offline navigation, presets, lighting and narrow layout passed')
}finally{await browser.close()}
