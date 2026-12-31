// Local stdio bridge. No filesystem access and no arbitrary API dispatch.
import {createInterface} from 'node:readline'
const base=new URL(process.env.OPENBOARD_URL||'http://127.0.0.1:8090')
if(base.protocol!=='https:'&&!(base.protocol==='http:'&&['127.0.0.1','localhost','[::1]'].includes(base.hostname)))throw Error('HTTPS required')
let token
async function api(method,args){
 const res=await fetch(new URL('/api/'+method,base),{
  method:'POST',redirect:'error',signal:AbortSignal.timeout(15000),
  headers:{'Content-Type':'application/json',Authorization:'Bearer '+(token||'')},
  body:JSON.stringify(args)
 })
 if(res.status===401)token=null
 const data=await res.json()
 if(!res.ok||data.error)throw Error(data.error?.message||'Request failed')
 return data.ok
}
const catalog=[
 ['projects','List active projects',[]],
 ['tasks','List tasks in a project',['project_id']],
 ['lanes','List project lanes',['project_id']],
 ['search_tasks','Find matching tasks',['query']],
 ['task_history','Show task history',['task_id']]
]
if(process.env.OPENBOARD_WRITE==='1')catalog.push(['create_task','Create a task',['lane_id','title']])
const tools=catalog.map(([name,description,required])=>({name,description,inputSchema:{
 type:'object',additionalProperties:false,required,properties:Object.fromEntries(required.map(k=>[k,{type:'string'}]))
}}))
const out=data=>console.log(JSON.stringify({jsonrpc:'2.0',...data}))
for await(const line of createInterface({input:process.stdin})){
 let msg
 try{msg=JSON.parse(line)}catch{out({id:null,error:{code:-32700,message:'Parse error'}});continue}
 if(msg?.id==null)continue
 const {id,method,params}=msg
 const reply=result=>out({id,result})
 if(method==='initialize')reply({protocolVersion:'2025-06-18',capabilities:{tools:{}},serverInfo:{name:'openboard-web',version:'1.0.0'}})
 else if(method==='ping')reply({})
 else if(method==='tools/list')reply({tools})
 else if(method==='tools/call'){
  const tool=tools.find(t=>t.name===params?.name)
  const a=params?.arguments||{}
  if(!tool||!tool.inputSchema.required.every(k=>typeof a[k]==='string'&&a[k].trim())){
   out({id,error:{code:-32602,message:'Invalid tool or arguments'}});continue
  }
  try{
   if(!token)token=(await api('login',{name:process.env.OPENBOARD_USER,password:process.env.OPENBOARD_PASSWORD})).token
   const args=Object.fromEntries(tool.inputSchema.required.map(k=>[k,a[k]]))
   if(tool.name==='projects')args.include_archived=false
   if(tool.name==='search_tasks')args.limit=40
   if(tool.name==='create_task')args.at_top=false
   reply({content:[{type:'text',text:JSON.stringify(await api(tool.name,args))}]})
  }catch(e){reply({isError:true,content:[{type:'text',text:e.message}]})}
 }else out({id,error:{code:-32601,message:'Method not found'}})
}
if(token)await api('logout',{}).catch(()=>{})
