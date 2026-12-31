// Run only against an empty, disposable CI instance.
import assert from 'node:assert/strict'
if(process.env.GITHUB_ACTIONS!=='true')throw Error('Requires disposable GitHub runner')
const call=async(method,args,token='')=>{
 const r=await fetch('http://127.0.0.1:8090/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)})
 const data=await r.json()
 assert.equal(r.status,200,method+' '+data.error?.message)
 assert(!data.error,method+' '+data.error?.message)
 return data.ok
}
const admin=(await call('login',{name:'admin',password:process.env.ADMIN_PASSWORD})).token
const pat=(await call('token_create',{scope:'sync',label:'CI',days:7},admin)).token
assert.equal((await call('sync_info',{},pat)).protocol,1)
const project=await call('create_project',{name:'Smoke'},admin)
const [lane]=await call('lanes',{project_id:project.id},admin)
const task=await call('create_task',{title:'Test',lane_id:lane.id,at_top:false},admin)
const data=Buffer.from('attachment').toString('base64')
await call('upload',{task_id:task.id,filename:'test.txt',data},pat)
const [file]=await call('sync_files',{},pat)
assert.equal(file.sha256.length,64)
assert.equal(await call('download',{id:file.id},pat),data)
const lines=await call('sync_pull',{since:0},pat)
assert(lines.some(l=>l.entity_id===task.id))
const result=await call('sync_push',{lines},pat)
assert.equal(result.skipped,lines.length)
console.log('Docker API, feed and attachments OK')
