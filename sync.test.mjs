// Real OpenBoard CLI on both sides. A test HTTP adapter replaces the Axum attachment routes.
import {gateway} from './gateway.mjs'
import {createServer} from 'node:http'
import {spawn,spawnSync} from 'node:child_process'
import {join,resolve} from 'node:path'
import {tmpdir} from 'node:os'
import {mkdtempSync,mkdirSync,rmSync,writeFileSync,readFileSync,realpathSync} from 'node:fs'
import assert from 'node:assert/strict'
const exe=process.env.TEST_OPENBOARD
if(!exe)throw Error('Set TEST_OPENBOARD to the absolute path of the original CLI')
const dir=realpathSync(mkdtempSync(join(tmpdir(),'openboard-e2e-')))
const conn=resolve(process.env.TEST_CONNECTOR||'connector')
const bin=join(conn,'bin',process.platform==='win32'?'web-sync.exe':'web-sync')
const stores={}
for(const name of ['server','client','other']){
 mkdirSync(join(dir,name))
 stores[name]=join(dir,name,'board.sqlite')
 writeFileSync(stores[name],'')
}
function command(store,args,input=''){
 const r=spawnSync(exe,args,{env:{...process.env,OPENBOARD_STORE:stores[store],OPENBOARD_CONNECTOR:'',OPENBOARD_ACTOR:store},input,encoding:'utf8',maxBuffer:32000000})
 if(r.status!==0)throw Error(args[0]+': '+r.stderr)
 return r.stdout
}
const cli=(name,...args)=>JSON.parse(command(name,args))
const listen=s=>new Promise(resolve=>s.listen(0,'127.0.0.1',resolve))
const url=s=>'http://127.0.0.1:'+s.address().port
const task=(db)=>cli(db,'export').tasks.find(t=>t.title==='original')
const core=createServer(async(req,res)=>{
 try{
  let b='';for await(const part of req)b+=part
  const a=JSON.parse(b),method=req.url.split('/').pop()
  let ok
  if(method==='add_attachment'){
   assert.equal(cli('server','export').tasks.find(t=>t.id===a.task_id).number,1)
   ok=cli('server','attach','WEB-1',a.source_path,'--name',a.filename)
  }else if(method==='attachment_path')ok=cli('server','attachments','WEB-1').find(f=>f.id===a.id).path
  else if(method==='remove_attachment')ok=cli('server','detach','WEB-1',a.id)
  else throw Error(method)
  res.end(JSON.stringify({ok}))
 }catch(e){console.error(e.message);res.end(JSON.stringify({error:{message:e.message}}))}
})
let web
try{
 await listen(core)
 const password='temporary-test-account'
 web=gateway(':memory:',password,url(core),'test',undefined,(args,input)=>command('server',args,input),join(dir,'server','attachments'))
 await listen(web)
 async function call(method,args,token='',status=200){
  const res=await fetch(url(web)+'/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)})
  assert.equal(res.status,status,method)
  return (await res.json()).ok
 }
 const admin=(await call('login',{name:'admin',password})).token
 const {token}=await call('token_create',{days:7,scope:'sync',label:'desktop'},admin)
 const read=(await call('token_create',{days:7,scope:'read',label:'viewer'},admin)).token
 await call('users',{},token,403)
 await call('sync_push',{lines:[]},read,403)
 await call('token_create',{},token,403)
 async function sync(name,mode='both',action='run',key=token){
  const cp=spawn(bin,[action],{env:{...process.env,OPENBOARD:exe,OPENBOARD_STORE:stores[name],OPENBOARD_CONNECTOR:'web-sync',OPENBOARD_ACTOR:'web-sync'}})
  let result=''
  cp.stdout.on('data',b=>result+=b)
  cp.stderr.on('data',b=>process.stderr.write(b))
  const done=new Promise(resolve=>cp.on('close',resolve))
  cp.stdin.end(JSON.stringify({contract:1,settings:{server:url(web),token:key,mode,files:true,deletes:true}}))
  assert.equal(await done,0,result)
  console.log(name,result.trim())
  return JSON.parse(result.trim().split('\n').at(-1))
 }
 for(const name of ['client','other'])cli(name,'connector','add',conn,'--yes')
 cli('client','project-add','Work','--key','WEB')
 cli('client','add','WEB','original')
 const path=join(dir,'local.txt')
 writeFileSync(path,'äΩ local')
 cli('client','attach','WEB-1',path)
 assert.equal((await sync('client','both','check')).ok,true)
 await sync('client')
 assert(task('server'))
 await sync('other','download','run',read)
 assert(task('other'))
 const bytes=name=>readFileSync(cli(name,'attachments','WEB-1')[0].path,'utf8')
 assert.equal(bytes('other'),'äΩ local')
 cli('client','edit','WEB-1','--notes','older client')
 cli('server','edit','WEB-1','--notes','newer server')
 writeFileSync(path,'second')
 cli('server','attach','WEB-1',path,'--name','other.txt')
 const conflict=await sync('client')
 assert.match(conflict.status,/older [1-9]/)
 assert.equal(task('client').notes,'newer server')
 assert.equal(task('server').notes,'newer server')
 assert.equal(cli('client','attachments','WEB-1').length,2)
 await sync('client')
 assert.equal(cli('server','attachments','WEB-1').length,2)
 const removed=cli('server','attachments','WEB-1').find(f=>f.filename==='other.txt')
 cli('server','detach','WEB-1',removed.id)
 await sync('client')
 assert.equal(cli('client','attachments','WEB-1').length,1)
 cli('client','edit','WEB-1','--notes','newest client')
 await sync('client')
 assert.equal(task('server').notes,'newest client')
 const entries=await call('token_list',{},admin)
 assert(!JSON.stringify(entries).includes(token))
 await call('token_revoke',{id:entries.find(t=>t.label==='desktop').id},admin)
 await call('sync_info',{},token,401)
 console.log('CLI sync, roles, conflict, files, retry, removal and revocation OK')
}finally{
 web?.close();core.close()
 rmSync(dir,{recursive:true,force:true})
}
