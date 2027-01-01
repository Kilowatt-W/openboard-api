import {test} from 'node:test'
import assert from 'node:assert/strict'
import {createServer} from 'node:http'
import {gateway} from './gateway.mjs'
import {mkdtempSync,rmSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'

test('Rollen, Kontensperre, Passwort, Neustart und API-Grenzen',async t=>{
 const dir=mkdtempSync(join(tmpdir(),'board-test-'))
 const address=s=>'http://127.0.0.1:'+s.address().port
 const listen=s=>new Promise(resolve=>s.listen(0,'127.0.0.1',resolve))
 const stop=s=>new Promise(resolve=>s.close(resolve))
 const core=createServer((req,res)=>res.end(JSON.stringify({ok:req.headers.authorization})))
 await listen(core)
 const password='test-account-password'
 const open=()=>gateway(join(dir,'db'),password,address(core),'private')
 let web=open()
 await listen(web)
 t.after(async()=>{await stop(web);await stop(core);rmSync(dir,{recursive:true})})
 async function call(token,method,args={},status=200){
  const r=await fetch(address(web)+'/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)})
  assert.equal(r.status,status,method)
  return (await r.json()).ok
 }
 const login=async(name,pass=password)=>(await call('','login',{name,password:pass})).token
 await call(password,'projects',{},401)
 const admin=await login('admin')
 await call(admin,'save_user',{name:'admin',active:false,role:'editor'},400)
 const entry={name:'alex',role:'viewer',active:true,password}
 await call(admin,'save_user',{...entry,create:true})
 let token=await login('alex')
 assert.equal(await call(token,'tasks'),'Bearer private')
 for(const method of ['create_task','delete_task','upstream','users','export_json','save_user','import_json'])await call(token,method,{},403)
 await call(admin,'save_user',{...entry,role:'editor'})
 await call(token,'tasks',{},401)
 token=await login('alex')
 await call(token,'create_task')
 await call(token,'update_project',{},403)
 await call(admin,'attachment_path',{},403)
 await call(admin,'save_user',{...entry,active:false})
 await call(token,'tasks',{},401)
 await call('','login',{name:'alex',password},401)
 await call(admin,'password',{current:password,password:password+'2'})
 await call(admin,'users',{},401)
 await stop(web);web=open();await listen(web)
 await call('','login',{name:'admin',password},401)
 const next=await login('admin',password+'2')
 assert.equal((await call(next,'users')).length,2)
 await call(next,'logout')
 await call(next,'me',{},401)
})
test('MCP und API verwenden dieselben Leserechte',async t=>{
 const {spawn}=await import('node:child_process')
 const core=createServer((req,res)=>{
  assert.equal(req.headers['x-board-user'],'robot')
  res.end(JSON.stringify({ok:['Demo']}))
 })
 const listen=s=>new Promise(resolve=>s.listen(0,'127.0.0.1',resolve))
 const address=s=>'http://127.0.0.1:'+s.address().port
 await listen(core)
 const password='test-account-password'
 const web=gateway(':memory:',password,address(core),'private')
 await listen(web)
 t.after(()=>{web.close();core.close()})
 const call=(method,args,token='')=>fetch(address(web)+'/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)}).then(r=>r.json())
 const admin=(await call('login',{name:'admin',password})).ok.token
 await call('save_user',{create:true,name:'robot',active:true,password,role:'viewer'},admin)
 const p=spawn(process.execPath,['mcp.mjs'],{env:{...process.env,OPENBOARD_URL:address(web),OPENBOARD_USER:'robot',OPENBOARD_PASSWORD:password,OPENBOARD_WRITE:'1'}})
 const messages=['projects','create_task'].map((name,id)=>JSON.stringify({jsonrpc:'2.0',id,method:'tools/call',params:{name,arguments:{lane_id:'a',title:'Demo'}}}))
 let body=''
 p.stdout.on('data',part=>body+=part)
 const end=new Promise(resolve=>p.on('close',resolve))
 p.stdin.end(messages.join('\n')+'\n')
 assert.equal(await end,0)
 const [read,write]=body.trim().split('\n').map(line=>JSON.parse(line).result)
 assert.equal(read.content[0].text,'["Demo"]')
 assert.equal(write.isError,true)
})
test('Originalversion, Releases, Cache und Ausfall',async()=>{
 const {monitor}=await import('./upstream.mjs')
 const rev='a'.repeat(40)
 let head=rev,tag='v0.3.0',calls=0
 const mock=async url=>{
  calls++
  return Response.json(url.includes('/compare/')?{status:'ahead',ahead_by:3}:url.endsWith('main')?{sha:head}:{tag_name:tag})
 }
 const check=monitor(rev,tag,mock)
 assert.equal((await check()).status,'identical')
 await check()
 assert.equal(calls,2)
 tag='v0.4.0'
 assert.equal((await monitor(rev,'v0.3.0',mock)()).newRelease,true)
 head='b'.repeat(40)
 const result=await monitor(rev,tag,mock)()
 assert.equal(result.count,3)
 assert.equal(result.newRelease,false)
 assert.equal((await monitor(rev,tag,async()=>{throw Error()})()).offline,true)
})
test('Password policy: default 10, configurable, existing logins unaffected',async t=>{
 const previous=process.env.MIN_PASSWORD_LENGTH
 const dir=mkdtempSync(join(tmpdir(),'board-policy-'))
 const file=join(dir,'accounts.sqlite')
 let web
 const start=async()=>{
  web=gateway(file,'0123456789','http://127.0.0.1:0','unused')
  await new Promise(resolve=>web.listen(0,'127.0.0.1',resolve))
 }
 const stop=()=>new Promise(resolve=>web.close(resolve))
 t.after(async()=>{
  if(web?.listening)await stop()
  if(previous===undefined)delete process.env.MIN_PASSWORD_LENGTH
  else process.env.MIN_PASSWORD_LENGTH=previous
  rmSync(dir,{recursive:true})
 })
 async function call(method,args={},token='',status=200){
  const res=await fetch('http://127.0.0.1:'+web.address().port+'/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)})
  assert.equal(res.status,status,method)
  return (await res.json()).ok
 }
 delete process.env.MIN_PASSWORD_LENGTH
 await start()
 const login=async()=>(await call('login',{name:'admin',password:'0123456789'})).token
 let token=await login()
 assert.equal((await call('me',{},token)).minPasswordLength,10)
 const create={name:'testuser',role:'viewer',active:true,create:true}
 await call('save_user',{...create,password:'123456789'},token,400)
 await call('save_user',{...create,password:'1234567890'},token)
 await stop()
 process.env.MIN_PASSWORD_LENGTH='14'
 await start()
 token=await login()
 assert.equal((await call('me',{},token)).minPasswordLength,14)
 await call('password',{current:'0123456789',password:'1234567890123'},token,400)
 await call('password',{current:'0123456789',password:'12345678901234'},token)
 await stop()
 process.env.MIN_PASSWORD_LENGTH='9'
 assert.throws(()=>gateway(file,'unused','unused','unused'),/MIN_PASSWORD_LENGTH/)
})
