import {realpath,readFile,stat} from 'node:fs/promises'
import {join,dirname} from 'node:path'
import {createHash,randomBytes} from 'node:crypto'
import {spawn} from 'node:child_process'
const digest=t=>createHash('sha256').update(t).digest('hex')
const random=()=>randomBytes(32).toString('hex')
function requireThat(ok,status=400,message='Ungültige Synchronisierungsdaten'){
 if(!ok)throw Object.assign(new Error(message),{status})
}
export function tokens(db){
 db.exec(`CREATE TABLE IF NOT EXISTS personal_tokens(
 id TEXT PRIMARY KEY, owner TEXT NOT NULL, label TEXT NOT NULL, digest TEXT UNIQUE NOT NULL,
 created INTEGER NOT NULL, expires INTEGER NOT NULL, scope TEXT NOT NULL, last_used INTEGER)`)
 return {
  revoke(owner){db.prepare('DELETE FROM personal_tokens WHERE owner=?').run(owner)},
  identity(token){
   if(!token?.startsWith('ob_'))return
   const row=db.prepare('SELECT * FROM personal_tokens WHERE digest=? AND expires>?').get(digest(token),Date.now())
   requireThat(row,401,'Token abgelaufen oder widerrufen')
   db.prepare('UPDATE personal_tokens SET last_used=? WHERE id=?').run(Date.now(),row.id)
   return {name:row.owner,scope:row.scope}
  },
  manage(name,role,method,a){
   if(method==='token_create'){
    requireThat(typeof a.label==='string'&&a.label.trim().length&&a.label.length<=60)
    requireThat(['read','sync'].includes(a.scope)&&[7,30,90,365].includes(a.days))
    requireThat(a.scope==='read'||role!=='viewer',403,'Nur Lesezugriff möglich')
    const token='ob_'+random()
    db.prepare('INSERT INTO personal_tokens VALUES(?,?,?,?,?,?,?,NULL)').run(random(),name,a.label.trim(),digest(token),Date.now(),Date.now()+86400000*a.days,a.scope)
    return {token}
   }
   if(method==='token_revoke')db.prepare('DELETE FROM personal_tokens WHERE owner=? AND id=?').run(name,a.id)
   return db.prepare('SELECT id,label,scope,expires,last_used FROM personal_tokens WHERE owner=? ORDER BY created DESC').all(name)
  }
 }
}

// Fixed CLI commands only. Neither paths nor command arguments come from request strings.
export function cli(args,input=''){
 return new Promise((resolve,reject)=>{
  const child=spawn('/app/board',['--cli',...args],{env:{OPENBOARD_STORE:'/data/OpenBoard.sqlite',OPENBOARD_ACTOR:'web-sync'},timeout:90000})
  const parts=[]
  let size=0
  child.stdout.on('data',buf=>{size+=buf.length;if(size>128*1024*1024)child.kill();else parts.push(buf)})
  child.stderr.resume()
  child.stdin.on('error',()=>{})
  child.on('error',reject)
  child.on('close',code=>code===0?resolve(Buffer.concat(parts).toString()):reject(Error('CLI failed')))
  child.stdin.end(input)
 })
}
function baseline(data,device){
 const rows=[],projects=new Map(data.tasks.map(t=>[t.id,t.project_id]))
 for(const [entity,table] of Object.entries({project:'projects',lane:'lanes',label:'labels',cycle:'cycles',module:'modules',task:'tasks',pin:'pins',link:'links',outside:'outside_links',time:'time_entries'})){
  for(const item of data[table]||[]){
   const {agent,agent_session,agent_claim,label_ids,...value}=item
   const project_id=entity==='project'?item.id:item.project_id||projects.get(item.source_item||item.task_id)||''
   function emit(field,next){
    rows.push({id:device+':base-'+entity+'-'+item.id+'-'+field,device,clock:'0000000000001-'+(field?'0001':'0000')+'-'+device,
     entity,entity_id:item.id,project_id,op:field?'set':'create',field,new:next,old:null,at:data.exported_at,actor:'web-sync'})
   }
   emit('',value)
   if(label_ids?.length)emit('label_ids',label_ids)
  }
 }
 return rows
}
export function syncService(run=cli,root="/data/attachments"){
 let queue=Promise.resolve()
 return function sync(method,a,user,changed){
  const job=queue.then(async()=>{
   if(method==='sync_info'){
    const {device}=JSON.parse(await run(['apply']))
    return {protocol:1,device,name:user.name,role:user.role}
   }
   if(method==='sync_files'||method==='sync_base'){
    const data=JSON.parse(await run(['export']))
    if(method==='sync_files'){
     const files=[]
     for(const a of data.attachments||[]){
      const {id,task_id,filename,size_bytes,storage_key}=a
      const item={id,task_id,filename,size_bytes}
      if(size_bytes>0&&size_bytes<=10485760){
       requireThat(typeof storage_key==='string'&&/^[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?$/.test(storage_key))
       const path=await realpath(join(root,storage_key))
       requireThat(dirname(path)===root&&(await stat(path)).size===size_bytes)
       item.sha256=digest(await readFile(path))
      }
      files.push(item)
     }
     return files
    }
    const raw=await run(['changes','--since','0'])
    const known=new Set()
    for(const text of raw.split('\n')){
     if(!text)continue
     const line=JSON.parse(text)
     if(line.op==='create')known.add(line.entity+':'+line.entity_id)
    }
    return baseline(data,JSON.parse(await run(['apply'])).device)
      .filter(row=>!known.has(row.entity+':'+row.entity_id))
   }
   if(method==='sync_pull'){
    requireThat(Number.isSafeInteger(a.since)&&a.since>=0)
    const raw=await run(['changes','--since',String(a.since)])
    return raw.split('\n').filter(Boolean).slice(0,250).map(line=>JSON.parse(line))
   }
   requireThat(method==='sync_push'&&user.role!=='viewer',403,'Schreibrecht fehlt')
   requireThat(Array.isArray(a.lines)&&a.lines.length>0&&a.lines.length<=250)
   const lines=a.lines.map(line=>{
    requireThat(line&&typeof line.id==='string'&&line.id.startsWith(line.device+':')&&typeof line.clock==='string')
    requireThat(user.role==='admin'||['task','pin','time','link'].includes(line.entity)||(line.entity==='lane'&&line.op==='order'&&line.field==='tasks'),403,'Projektänderungen benötigen Administration')
    requireThat(Number(line.clock.split('-')[0])<=Date.now()+300000,400,'Gerätezeit prüfen')
    return JSON.stringify({...line,actor:user.name})
   })
   const result=JSON.parse(await run(['apply'],lines.join('\n')+'\n'))
   if(result.applied||result.renumbered)changed()
   return result
  })
  queue=job.catch(()=>{})
  return job
 }
}
