const {chromium}=require(require.resolve('playwright',{paths:[require('path').resolve('.test-ui'),__dirname]}))
const {createServer}=require('node:http')
const fs=require('node:fs')
const assert=require('node:assert/strict')
const listen=s=>new Promise(resolve=>s.listen(0,'127.0.0.1',resolve))
const address=s=>'http://127.0.0.1:'+s.address().port
;(async()=>{
 const {gateway}=await import('./gateway.mjs')
 const data={projects:[],tasks:[],lanes:[{id:'a',name:'Backlog',status:'backlog'},{id:'b',name:'Done',status:'done'}]}
 const core=createServer(async(req,res)=>{
  const path=req.url
  if(!path.startsWith('/api/')){
   const file={'/':'index.html','/app.js':'.test-ui/app.js','/style.css':'style.css'}[path]
   res.setHeader('content-type',path==='/'?'text/html':path.endsWith('.js')?'application/javascript':'text/css')
   return res.end(fs.readFileSync(file))
  }
  let body=''
  for await(const part of req)body+=part
  const name=path.slice(5),args=JSON.parse(body)
  let ok=data[name]||[]
  if(name==='create_project'){ok={id:'p',key:'WEB',...args};data.projects.push(ok)}
  if(name==='create_task'){ok={id:'t',number:1,kind:'task',priority:'none',label_ids:[],...args};data.tasks.push(ok)}
  if(name==='update_task_from')data.tasks=[args.task]
  if(name==='move_task')data.tasks[0].lane_id=args.lane_id
  res.end(JSON.stringify({ok}))
 })
 await listen(core)
 const password='test-account-password'
 const web=gateway(':memory:',password,address(core),'test',async()=>({revision:'a'.repeat(40),head:'b'.repeat(40),latest:'v0.4.0',newRelease:true,count:3,status:'ahead'}))
 await listen(web)
 let b
 try{
 b=await chromium.launch({channel:'msedge',headless:true})
 const page=await b.newPage()
 page.setDefaultTimeout(4500)
 const errors=[]
 page.on('pageerror',e=>errors.push(e.message))
 const click=s=>page.getByText(s,{exact:true}).first().click()
 const login=async name=>{
  await page.fill('[name=name]',name)
  await page.fill('[name=password]',password)
  await click('Anmelden')
 }
 await page.goto(address(web))
 await login('admin')
 await page.getByText('OpenBoard Web · v0.3.0').waitFor()
 assert.deepEqual(await page.locator('footer a').evaluateAll(nodes=>nodes.map(a=>a.href)),['https://github.com/Kilowatt-W/openboard-api','https://github.com/igorsyrbu/openboard'])
 await page.waitForSelector('.upstream.available')
 assert.equal(await page.locator('.upstream a').count(),2)
 await page.fill('main [name=name]','Webprojekt')
 await click('Erstellen')
 await click('＋ Aufgabe')
 await page.fill('[name=title]','Prüfkarte')
 await page.fill('[name=notes]','Notiz')
 await click('Speichern')
 await page.waitForSelector('article')
 await page.dragAndDrop('article','.done')
 await page.waitForSelector('.done article')
 await click('Prüfkarte')
 assert.equal(await page.inputValue('textarea'),'Notiz')
 await page.keyboard.press('Escape')
 for(const width of [390,1280]){
  await page.setViewportSize({width,height:820})
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'overflow '+width)
 }
 await click('admin · Benutzerverwaltung')
 await click('Persönliche API-Tokens · Web Sync')
 await page.fill('.modal [name=label]','browser-test')
 await click('Token erstellen')
 await page.waitForSelector('[aria-label="Neuer Token"]')
 assert.match(await page.inputValue('[aria-label="Neuer Token"]'),/^ob_[a-f0-9]{64}$/)
 page.once('dialog',dialog=>dialog.accept())
 await click('Widerrufen')
 await page.getByText('Widerrufen',{exact:true}).waitFor({state:'detached'})
 await click('Persönliche API-Tokens · Web Sync')
 await page.fill('.modal [name=name]','leser')
 assert.equal(await page.locator('.modal > form [name=password]').getAttribute('minlength'),process.env.MIN_PASSWORD_LENGTH||'10')
 await page.fill('.modal > form [name=password]',password)
 await click('Konto anlegen')
 await click('leser gespeichert')
 await page.keyboard.press('Escape')
 await click('Abmelden')
 await login('leser')
 await page.locator('footer .project-links').waitFor()
 await click('Prüfkarte')
 await click('Notiz')
 assert.equal(await page.locator('.upstream,.modal textarea,.check,button[title="Projekt anlegen"]').count(),0)
 assert.deepEqual(errors,[])
 console.log('UI OK including admin and reader')
 }finally{await b?.close();web.close();core.close()}
})()
