const repo='igorsyrbu/openboard'
export function monitor(revision,release,request=fetch){
 let cache,pending
 async function get(path){
  const res=await request('https://api.github.com/repos/'+repo+'/'+path,{
   headers:{'user-agent':'OpenBoard-Web-Check'},signal:AbortSignal.timeout(8000),redirect:'error'
  })
  if(!res.ok)throw Error('GitHub HTTP '+res.status)
  return res.json()
 }
 async function refresh(){
  const [head,latest]=await Promise.all([get('commits/main'),get('releases/latest')])
  if(!/^[a-f0-9]{40}$/.test(head.sha)||typeof latest.tag_name!=='string'||!latest.tag_name)throw Error('Invalid response')
  const diff=head.sha===revision?{status:'identical',ahead_by:0}:await get('compare/'+revision+'...'+head.sha+'?per_page=1')
  if(!['ahead','identical','behind','diverged'].includes(diff.status))throw Error('Invalid comparison')
  return {revision,release,head:head.sha,status:diff.status,count:diff.ahead_by,
   latest:latest.tag_name,newRelease:latest.tag_name!==release,checked:Date.now()}
 }
 return async(force=false)=>{
  if(!/^[a-f0-9]{40}$/.test(revision)||!release)return {offline:true}
  if(cache&&Date.now()-cache.checked<(force?60000:cache.offline?300000:21600000))return cache
  if(!pending)pending=refresh().catch(()=>({revision,release,offline:true,checked:Date.now()}))
    .then(value=>cache=value).finally(()=>{pending=null})
  return pending
 }
}
