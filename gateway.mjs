import {dirname} from 'node:path'
import {writeFile,readFile,realpath,stat,unlink} from 'node:fs/promises'
import {DatabaseSync} from 'node:sqlite'
import {randomBytes,scryptSync,timingSafeEqual} from 'node:crypto'
import {createServer} from 'node:http'
import {spawn} from 'node:child_process'
import {pathToFileURL} from 'node:url'

const read=new Set('projects tasks archived_tasks task_history subtasks labels modules cycles lanes pins item_links blocked_task_ids time_entries search_tasks attachments download'.split(' '))
const write=new Set('create_task update_task_from move_task set_task_status archive_task restore_task delete_task set_task_labels pin_item unpin_item create_item_link delete_item_link start_timer stop_timer log_time delete_time_entry upload remove_attachment'.split(' '))
const manage=new Set('create_project update_project set_project_archived move_project project_repository set_project_repository create_label update_label delete_label create_module update_module set_module_archived delete_module create_cycle update_cycle delete_cycle create_lane rename_lane move_lane delete_lane set_lane_status export_json export_project_json import_json'.split(' '))
const random=()=>randomBytes(32).toString('hex')
const hash=(pass,salt)=>scryptSync(pass,salt,64,{N:131072,r:8,p:1,maxmem:160*1024*1024})
function check(ok,status=400,message='Eingabe ungültig'){
 if(!ok)throw Object.assign(new Error(message),{status})
}
function passwordMinimum(){
 const value=process.env.MIN_PASSWORD_LENGTH||'10'
 if(!/^\d+$/.test(value)||Number(value)<10||Number(value)>256)throw Error('MIN_PASSWORD_LENGTH muss eine ganze Zahl von 10 bis 256 sein')
 return Number(value)
}
function normalize(name){
 check(typeof name==='string'&&/^[a-z0-9._-]{2,40}$/i.test(name),400,'Benutzername benötigt 2 bis 40 Zeichen (a-z, 0-9, Punkt, Bindestrich, Unterstrich)')
 return name.toLowerCase()
}

import {tokens,syncService} from './sync.mjs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {monitor} from './upstream.mjs'
export function gateway(file,initial,core,key,updates=monitor(process.env.OPENBOARD_REV,process.env.OPENBOARD_RELEASE),runner,attachmentRoot="/data/attachments"){
 const minPasswordLength=passwordMinimum()
 function validate(pass){
  check(typeof pass==='string'&&Array.from(pass.trim()).length>=minPasswordLength&&pass.length<=256,400,'Passwort muss '+minPasswordLength+' bis 256 Zeichen lang sein')
 }
 const db=new DatabaseSync(file)
 db.exec("CREATE TABLE IF NOT EXISTS accounts(name TEXT PRIMARY KEY, role TEXT NOT NULL, active INTEGER NOT NULL, salt TEXT NOT NULL, digest BLOB NOT NULL)")
 const personal=tokens(db), sync=syncService(runner,attachmentRoot)
 const list=()=>db.prepare('SELECT name,role,active FROM accounts ORDER BY name').all()
 const lookup=name=>db.prepare('SELECT * FROM accounts WHERE name=?').get(name)
 function insert(name,role,password){
  validate(password)
  const salt=random()
  db.prepare('INSERT INTO accounts VALUES (?,?,1,?,?)').run(name,role,salt,hash(password,salt))
 }
 if(!list().length)insert('admin','admin',initial)
 const sessions=new Map(), failures=[]
 let version=random()
 function revoke(name){
  personal.revoke(name)
  for(const [id,s] of sessions)if(s.name===name)sessions.delete(id)
 }
 function verify(user,pass){
  const now=Date.now()
  while(failures.length&&failures[0]<now-60000)failures.shift()
  check(failures.length<12,429,'Zu viele Fehlversuche. Bitte eine Minute warten.')
  check(typeof pass==='string'&&pass.length<=256)
  const digest=hash(pass,user?.salt||random())
  if(!user?.active||!timingSafeEqual(digest,user.digest)){
   failures.push(now)
   check(false,401,'Anmeldung fehlgeschlagen')
  }
 }
 function account(method,a,token,pat){
  const now=Date.now()
  for(const [id,s] of sessions)if(s.until<=now)sessions.delete(id)
  if(method==='login'){
   const name=normalize(a.name)
   const user=lookup(name)
   verify(user,a.password)
   const id=random()
   sessions.set(id,{name,until:now+8*3600000})
   return {token:id,name,role:user.role}
  }
  const session=pat||sessions.get(token)
  check(session,401,'Bitte erneut anmelden')
  const user=lookup(session.name)
  check(user?.active,401)
  const {name}=user
  const role=pat?.scope==='read'?'viewer':user.role
  if(pat)check(read.has(method)||(role!=='viewer'&&write.has(method))||['sync_info','sync_files','sync_base','sync_pull','sync_push'].includes(method),403,'Tokenrecht fehlt')
  if(['token_create','token_revoke','token_list'].includes(method))return personal.manage(name,role,method,a)
  if(method.startsWith('sync_')){
   check(pat,403,'Persönlicher Token erforderlich')
   return sync(method,a,{name,role},()=>{version=random()})
  }
  if(method==='upstream'){
   check(role==='admin',403)
   return updates(a.force===true)
  }
  if(method==='me')return {name,role,version,minPasswordLength,webVersion:'0.3.1'}
  if(method==='logout')return sessions.delete(token)
  if(method==='password'){
   validate(a.password)
   verify(user,a.current)
   const salt=random()
   db.prepare('UPDATE accounts SET salt=?,digest=? WHERE name=?').run(salt,hash(a.password,salt),name)
   revoke(name)
   return true
  }
  if(method==='users'||method==='save_user'){
   check(role==='admin',403)
   if(method==='users')return list()
   const target=normalize(a.name)
   check(target!==name,400,'Eigenes Konto kann hier nicht geändert werden')
   check(['viewer','editor','admin'].includes(a.role)&&typeof a.active==='boolean')
   if(a.create===true){
    check(!lookup(target)&&a.active,409,'Name bereits vergeben')
    insert(target,a.role,a.password)
   }else{
    check(lookup(target),404)
    if(a.password){
     validate(a.password)
     const salt=random()
     db.prepare('UPDATE accounts SET role=?,active=?,salt=?,digest=? WHERE name=?').run(a.role,+a.active,salt,hash(a.password,salt),target)
    }else db.prepare('UPDATE accounts SET role=?,active=? WHERE name=?').run(a.role,+a.active,target)
    revoke(target)
   }
   return list()
  }
  check(read.has(method)||(role!=='viewer'&&write.has(method))||(role==='admin'&&manage.has(method)),403,'Berechtigung fehlt')
 }
 const server=createServer(async(req,res)=>{
  function send(status,data){
   res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})
   res.end(JSON.stringify(data))
  }
  try{
   const url=req.url
   if(req.method==='GET'&&['/','/app.js','/style.css','/health'].includes(url)){
    const r=await fetch(core+url)
    res.writeHead(r.status,{'Content-Type':r.headers.get('content-type')||'text/plain','Cache-Control':'no-store','Content-Security-Policy':"default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",'X-Content-Type-Options':'nosniff'})
    return res.end(Buffer.from(await r.arrayBuffer()))
   }
   const method=/^\/api\/([a-z_]+)$/.exec(url)?.[1]
   check(req.method==='POST'&&method,404)
   check(req.headers['content-type']?.split(';')[0]==='application/json',415)
   const chunks=[]
   let size=0
   for await(const part of req){
    size+=part.length
    check(size<=((method==='import_json'||method==='sync_push')?33554432:method==='upload'?14100000:2097152),413)
    chunks.push(part)
   }
   let body=Buffer.concat(chunks)
   let a
   try{a=JSON.parse(body)}catch{check(false)}
   check(a&&typeof a==='object'&&!Array.isArray(a))
   const token=req.headers.authorization?.match(/^Bearer ((?:ob_)?[a-f0-9]{64})$/)?.[1]
   const pat=personal.identity(token)
   const result=account(method,a,token,pat)
   const actor=pat?.name||sessions.get(token)?.name
   if(result!==undefined)return send(200,{ok:await result})
   let target=method, temp
   if(method==='upload'){
    check(typeof a.data==='string'&&typeof a.filename==='string'&&a.filename.length<=240&&!/[\\/\x00-\x1f]/.test(a.filename))
    const bytes=Buffer.from(a.data,'base64')
    check(bytes.length>0&&bytes.length<=10485760,413)
    temp=join(tmpdir(),'board-'+random())
    await writeFile(temp,bytes,{flag:'wx',mode:0o600})
    target='add_attachment'
    body=JSON.stringify({task_id:a.task_id,source_path:temp,filename:a.filename})
   }
   if(method==='download')target='attachment_path'
   if(method==='set_project_repository'){
    check(typeof a.folder==='string'&&(!a.folder||/^[a-zA-Z0-9_-][a-zA-Z0-9._-]{0,99}$/.test(a.folder)))
    let path=null
    if(a.folder){
     path=await realpath('/repos/'+a.folder).catch(()=>null)
     check(path&&dirname(path)==='/repos',400,'Repository unter /repos nicht gefunden')
    }
    body=JSON.stringify({project_id:a.project_id,path})
   }
   try{
    const r=await fetch(core+'/api/'+target,{method:'POST',headers:{'X-Board-User':actor,Authorization:'Bearer '+key,'Content-Type':'application/json'},body})
    const data=await r.json()
    if(r.ok&&!data.error&&method==='download'){
     const path=await realpath(data.ok)
     check(dirname(path)===attachmentRoot&&(await stat(path)).size<=10485760,403)
     data.ok=(await readFile(path)).toString('base64')
    }
    if(r.ok&&!data.error&&!read.has(method))version=random()
    send(r.status,data)
   }finally{if(temp)await unlink(temp)}
  }catch(e){
   send(e.status||502,{error:{message:e.status?e.message:'OpenBoard-Kern nicht erreichbar'}})
  }
 })
 server.on('close',()=>db.close())
 return server
}

if(import.meta.url===pathToFileURL(process.argv[1]).href){
 const key=random()
 const web=gateway('/data/accounts.sqlite',process.env.ADMIN_PASSWORD,'http://127.0.0.1:8081',key)
 delete process.env.ADMIN_PASSWORD
 const child=spawn('/app/board',[],{stdio:'inherit',env:{...process.env,BOARD_PASSWORD:key}})
 child.on('exit',code=>process.exit(code??1))
 for(const sig of ['SIGINT','SIGTERM'])process.on(sig,()=>{web.close();child.kill(sig)})
 web.listen(8080,'0.0.0.0')
}
