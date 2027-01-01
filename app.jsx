import React,{useEffect,useState as state} from 'react'
import {createRoot} from 'react-dom/client'

const kinds={task:'Aufgabe',bug:'Fehler',feature:'Funktion',improvement:'Verbesserung'}
const priorities={none:'Ohne Priorität',low:'Niedrig',medium:'Mittel',high:'Hoch',urgent:'Dringend'}
const statuses={backlog:'Backlog',todo:'Offen',doing:'In Arbeit',done:'Erledigt'}
const groups={labels:'Labels',modules:'Module',cycles:'Zyklen',lanes:'Spalten'}
const views={board:'▥  Board',list:'☷  Liste',overview:'◫  Übersicht',archive:'▤  Archiv',settings:'⚙  Einstellungen'}
const opts=o=>Object.entries(o).map(([v,n])=><option key={v} value={v}>{n}</option>)
const options=a=>opts(Object.fromEntries(a.map(x=>[x.id,x.name])))
const color=c=>/^#?[\da-f]{6}$/i.test(c||'')?'#'+c.slice(-6):'#7660cc'
const date=t=>new Date(t<1e11?t*1000:t).toLocaleString('de-DE')
const fields=e=>Object.fromEntries(new FormData(e.currentTarget))
sessionStorage.removeItem('board')
let token=sessionStorage.token||''
async function api(method,args={}){
 const res=await fetch('/api/'+method,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(args)})
 if(res.status===401&&method!=='login'&&method!=='password')endSession()
 if(!res.ok)throw Error((await res.json().catch(()=>null))?.error?.message||'Verbindung fehlgeschlagen')

 const data=await res.json()
 if(data.error)throw Error(data.error.message)
 return data.ok
}
async function download(id){
 const data=await api(id?'export_project_json':'export_json',{project_id:id})
 const a=document.createElement('a')
 a.href=URL.createObjectURL(new Blob([data],{type:'application/json'}))
 a.download='OpenBoard-'+(id||'alle')+'-'+Date.now()+'.json'
 a.click();setTimeout(()=>URL.revokeObjectURL(a.href),10000)
}

let generation=0
const roles={viewer:'Lesen',editor:'Bearbeitung',admin:'Administration'}
function Inbox({lanes,load}){
 const [rows,set]=state([]),[busy,lock]=state(false)
 async function receive(e){
  const file=e.target.files[0];e.target.value=''
  if(!file)return
  if(file.size>65536)throw Error('Textdatei zu groß')
  const lines=(await file.text()).split(/\r?\n/).map(x=>x.trim()).filter(Boolean)
  if(lines.length>100)throw Error('Bitte maximal 100 Zeilen importieren')
  set(lines)
 }
 async function start(e){
  e.preventDefault()
  const {lane_id}=fields(e)
  lock(true)
  try{
   for(let i=0;i<rows.length;i++){
    await api('create_task',{title:rows[i],lane_id,at_top:false})
    set(rows.slice(i+1))
   }
  }finally{lock(false);await load()}
 }
 return <details><summary>Textimport</summary>
 <form onSubmit={start} className="stack">
 <small>Eine Aufgabe pro Zeile, maximal 100 Zeilen.</small>
 <input type="file" accept=".txt,text/plain" disabled={busy} onChange={receive}/>
 <select name="lane_id" aria-label="Zielspalte" disabled={busy}>{options(lanes)}</select>
 {rows.length>0&&<><small>{rows.slice(0,3).join(' · ')}</small><button disabled={busy}>{rows.length} Aufgaben anlegen</button></>}
 </form></details>
}
function Tokens({me}){
 const [entries,set]=state([]),[token,reveal]=state('')
 useEffect(()=>{api('token_list').then(set)},[])
 async function add(e){
  e.preventDefault()
  const form=e.currentTarget,a=fields(e)
  const result=await api('token_create',{...a,days:Number(a.days)})
  reveal(result.token);form.reset();set(await api('token_list'))
 }
 return <details onToggle={e=>{if(!e.currentTarget.open)reveal('')}}><summary>Persönliche API-Tokens · Web Sync</summary>
 <p>Ein Token pro Gerät. Der Connector synchronisiert alle Projekte einschließlich Archiv und Anhängen. Bei Schreibzugriff werden lokale Änderungen auch zum Server gesendet.</p>
 <form onSubmit={add} className="stack">
 <input name="label" placeholder="Gerätename" required maxLength={60}/>
 <select name="scope" aria-label="Tokenrechte"><option value="read">Nur lesen</option>{me.role!=='viewer'&&<option value="sync">Synchronisieren · {roles[me.role]}</option>}</select>
 <select name="days" defaultValue="90" aria-label="Gültigkeit">{[7,30,90,365].map(n=><option key={n} value={n}>{n} Tage</option>)}</select>
 <button className="primary">Token erstellen</button></form>
 {token&&<p>Jetzt kopieren. Der Token wird nur einmal angezeigt.<input aria-label="Neuer Token" readOnly value={token} onFocus={e=>e.target.select()}/><button onClick={()=>reveal('')}>Ausblenden</button></p>}
 {entries.map(t=><p key={t.id}><b>{t.label}</b> · {t.scope==='read'?'Lesen':'Synchronisieren'}<br/><small>Gültig bis {date(t.expires)} · Zuletzt {t.last_used?date(t.last_used):'nie'}</small>
 <button onClick={async()=>{if(confirm('Token für '+t.label+' widerrufen?')){set(await api('token_revoke',{id:t.id}));reveal('')}}}>Widerrufen</button></p>)}</details>
}
function Accounts({me}){
 const [users,list]=state([]),[notice,info]=state('')
 useEffect(()=>{if(me.role==='admin')api('users').then(list)},[])
 async function save(e,user){
  e.preventDefault()
  const form=e.currentTarget, values=fields(e)
  const name=user?.name||values.name
  if(user&&values.active!=='on'&&!confirm(name+' sperren?'))return
  const result=await api('save_user',{...values,name,active:!user||values.active==='on',create:!user})
  list(result)
  if(!user)form.reset()
  else form.elements.password.value=''
  info(name+' gespeichert')
 }
 const secret=(required=true)=><input type="password" autoComplete="new-password" placeholder={required?'Neues Passwort · min. '+me.minPasswordLength+' Zeichen':'Passwort unverändert'} name="password" minLength={me.minPasswordLength} maxLength="256" required={required}/>
 return <>
 <h2>{me.name} · {roles[me.role]}</h2>
 <Tokens me={me}/>
 <details open={me.role!=='admin'}><summary>Eigenes Passwort ändern</summary>
 <form className="stack" onSubmit={async e=>{
  e.preventDefault();const a=fields(e)
  if(a.password!==a.repeat)throw Error('Passwörter stimmen nicht überein')
  await api('password',a);endSession()
 }}>
 <input name="current" type="password" autoComplete="current-password" placeholder="Bisheriges Passwort" required/>
 {secret()}<input name="repeat" type="password" autoComplete="new-password" placeholder="Neues Passwort wiederholen" required/>
 <button className="primary">Ändern und abmelden</button></form></details>
 {me.role==='admin'&&<>
 <h3>Benutzerverwaltung</h3>
 <p>Alle Konten sehen alle Projekte. Bearbeitung erlaubt Änderungen an Aufgaben. Die Administration verwaltet auch Projekte, Daten und Konten.</p>
 <form className="stack" onSubmit={e=>save(e,null)}>
 <input name="name" required placeholder="Benutzername" autoComplete="off"/>
 <select name="role" aria-label="Neue Rolle">{opts(roles)}</select>
 {secret()}<button className="primary">Konto anlegen</button></form>
 <p role="status">{notice}</p>
 {users.map(u=><details key={u.name+u.role+u.active}><summary>{u.name} · {roles[u.role]} {!u.active&&'· Gesperrt'}</summary>
 {u.name===me.name?<p>Dein eigenes Konto bleibt aktiv.</p>:<form className="stack" onSubmit={e=>save(e,u)}>
 <select name="role" aria-label="Rolle" defaultValue={u.role}>{opts(roles)}</select>
 <label><input type="checkbox" name="active" defaultChecked={!!u.active}/> Aktiv</label>
 {secret(false)}<button>Änderungen speichern und Sitzungen beenden</button></form>}</details>)}
 </>}</>
}
function endSession(){sessionStorage.removeItem('token');location.reload()}
function Attachments({id,write}){
 const [files,list]=state([])
 const refresh=async()=>list(await api('attachments',{task_id:id}))
 useEffect(()=>{refresh()},[id])
 async function upload(e){
  const file=e.target.files[0];e.target.value=''
  if(!file)return
  if(file.size>10485760)throw Error('Maximal 10 MiB pro Datei')
  const data=await new Promise((ok,fail)=>{
   const reader=new FileReader()
   reader.onload=()=>ok(reader.result.split(',')[1])
   reader.onerror=()=>fail(reader.error)
   reader.readAsDataURL(file)
  })
  await api('upload',{task_id:id,filename:file.name,data});await refresh()
 }
 async function get(file){
  const data=await api('download',{id:file.id})
  const bytes=Uint8Array.from(atob(data),c=>c.charCodeAt(0))
  const a=document.createElement('a')
  a.href=URL.createObjectURL(new Blob([bytes],{type:'application/octet-stream'}))
  a.download=file.filename;a.click();setTimeout(()=>URL.revokeObjectURL(a.href),10000)
 }
 return <details><summary>Anhänge ({files.length})</summary>
 {files.map(file=><div key={file.id}><button onClick={()=>get(file)}>↓ {file.filename}</button>
 {write&&<button onClick={async()=>{if(confirm('Anhang entfernen?')){await api('remove_attachment',{id:file.id});await refresh()}}}>Entfernen</button>}</div>)}
 {write&&<label>Datei hinzufügen · bis 10 MiB<input type="file" onChange={upload}/></label>}</details>
}
function Reader({t,db}){
 const [history,set]=state([])
 useEffect(()=>{api('task_history',{task_id:t.id}).then(set)},[t.id])
 return <><small>{db.p.key}-{t.number}</small><h2>{t.title}</h2><p>{t.notes}</p><small>{t.commit_id} {t.commit_date}</small>
 <p>{kinds[t.kind]} · {priorities[t.priority]} · {db.lanes.find(x=>x.id===t.lane_id)?.name}</p>
 <p>{[t.due_date,db.modules.find(x=>x.id===t.module_id)?.name,db.cycles.find(x=>x.id===t.cycle_id)?.name,...db.labels.filter(x=>t.label_ids.includes(x.id)).map(x=>x.name)].filter(Boolean).join(' · ')}</p>
 <Attachments id={t.id} write={false}/><details><summary>Verlauf</summary>{history.map((x,i)=><p key={i}>{date(x.at)} · {x.actor} · {x.field} · {x.new_value}</p>)}</details></>
}
function Upstream(){
 const [info,set]=state(null),[busy,lock]=state(false)
 async function check(force=false){
  lock(true)
  try{set(await api('upstream',{force}))}
  catch{set({offline:true})}
  finally{lock(false)}
 }
 useEffect(()=>{
  check()
  const timer=setInterval(()=>check(),3600000)
  return ()=>clearInterval(timer)
 },[])
 const newer=info?.status==='ahead',changed=info?.status==='diverged'
 const notify=newer||changed||info?.newRelease
 const url='https://github.com/igorsyrbu/openboard'
 return <section className={'upstream'+(notify?' available':'')} aria-live="polite">
 <div><strong>{!info?'Originalversion wird geprüft …':info.offline?'Versionsprüfung nicht erreichbar':info.newRelease?'Neues OpenBoard-Release · '+info.latest:newer?'Änderungen am Original verfügbar':changed?'Originalzweig abgewichen':info.status==='behind'?'Eigener Stand vor main':'OpenBoard-Kern aktuell'}</strong>
 {info?.revision&&<small> Eingebunden · {info.revision.slice(0,8)}{info.latest&&' · Letztes Release '+info.latest}</small>}
 {info?.checked&&<small> Geprüft · {new Date(info.checked).toLocaleString('de-DE')}</small>}</div>
 <div>{(newer||changed)&&<a target="_blank" rel="noopener noreferrer" href={url+'/compare/'+info.revision+'...'+info.head}>{info.count} {info.count===1?'Commit':'Commits'} ansehen ↗</a>}
 {info?.latest&&<a target="_blank" rel="noopener noreferrer" href={url+'/releases/tag/'+encodeURIComponent(info.latest)}>Release ansehen ↗</a>}
 <button type="button" disabled={busy} onClick={()=>check(true)}>{busy?'Prüfe …':'Jetzt prüfen'}</button></div>
 </section>
}
function App(){
 const [accounts,manage]=state(false)
 const [finding,find]=state(false)
 const [db,set]=state(null),[view,show]=state('board'),[edit,open]=state(null)
 const [q,search]=state(''),[filter,select]=state(''),[dark,theme]=state(localStorage.dark==='true')
 const [error,warn]=state(''),[projectForm,adding]=state(false)
 const {projects=[],p,tasks=[],lanes=[],labels=[],modules=[],cycles=[],pins=[],blocked_task_ids:blocked=[],archived_tasks=[]}=db||{}
 const admin=db?.me.role==='admin',write=admin||db?.me.role==='editor'
 const project_id=p?.id
 useEffect(()=>{
  if(!db)return
  const timer=setInterval(async()=>{
   if(document.hidden||edit||accounts||projectForm||finding||view==='settings')return
   const me=await api('me')
   if(me.version!==db.me.version)await load()
  },15000)
  return ()=>clearInterval(timer)
 },[db,edit,accounts,projectForm,finding,view])
 async function load(id=project_id||localStorage.project){
  const turn=++generation
  const me=await api('me')
  const projects=await api('projects',{include_archived:true})
  const p=projects.find(x=>x.id===id&&!x.archived)||projects.find(x=>!x.archived)
  const data={projects,p,me}
  if(p)await Promise.all('tasks lanes modules cycles labels pins archived_tasks blocked_task_ids'.split(' ').map(async key=>data[key]=await api(key,{project_id:p.id})))
  if(turn!==generation)return
  if(p?.id!==project_id){select('');search('');show('board');open(null)}
  localStorage.project=p?.id||''
  set(data)
 }
 async function run(method,args,after){
  const result=await api(method,args)
  await load(method==='create_project'?result.id:project_id)
  after?.(result)
 }
 function create(lane_id,parent_id=null){
  open({lane_id,parent_id,title:'',notes:'',priority:'none',kind:'task',label_ids:[]})
 }
 useEffect(()=>{
  function fail(e){e.preventDefault();warn(e.reason?.message||'Verbindung fehlgeschlagen')}
  window.addEventListener('unhandledrejection',fail)
  if(token)load()
  return ()=>window.removeEventListener('unhandledrejection',fail)
 },[])
 useEffect(()=>{
  const key=e=>{
   if(e.key==='Escape'){open(null);adding(false);find(false);manage(false);warn('');return}
   if(finding||accounts)return
   if((e.ctrlKey||e.metaKey)&&e.key==='k'&&p&&!edit&&!projectForm){e.preventDefault();find(true);return}
   if(edit||projectForm||!p||e.ctrlKey||e.metaKey||/INPUT|TEXTAREA|SELECT/.test(e.target.tagName))return
   if(write&&e.key==='n')create(lanes[0]?.id)
   if(e.key==='/'){e.preventDefault();document.querySelector('#search')?.focus()}
  }
  window.addEventListener('keydown',key)
  return ()=>window.removeEventListener('keydown',key)
 })
 const code=t=>p.key+'-'+t.number
 const pinned=t=>pins.some(x=>x.item_id===t.id)
 const matches=t=>[t.title,t.notes,code(t),...labels.filter(x=>t.label_ids.includes(x.id)).map(x=>x.name)].join(' ').toLowerCase().includes(q.toLowerCase())&&
 (!filter||[t.kind,t.priority,t.module_id,t.cycle_id,...t.label_ids,pinned(t)&&'star',blocked.includes(t.id)&&'blocked'].includes(filter))
 const visible=(view==='archive'?archived_tasks:tasks).filter(matches)
 const done=tasks.filter(x=>x.status==='done').length
 const progress=Math.round(100*done/(tasks.length||1))
 const addProject=<form className="stack" onSubmit={e=>{e.preventDefault();run('create_project',fields(e),()=>adding(false))}}>
 <h2>Projekt anlegen</h2><input name="name" required autoFocus placeholder="Projektname"/><button className="primary">Erstellen</button></form>
 function drop(e,lane_id,before){
  if(!write)return
  e.preventDefault();e.stopPropagation()
  const id=e.dataTransfer.getData('text/plain')
  if(id===before||!tasks.some(x=>x.id===id))return
  const list=tasks.filter(x=>x.lane_id===lane_id&&x.id!==id)
  run('move_task',{id,lane_id,index:before?list.findIndex(x=>x.id===before):list.length})
 }
 function card(t){
  const parent=tasks.find(x=>x.id===t.parent_id)
  return <article key={t.id} draggable={write&&view==='board'} onDragStart={e=>e.dataTransfer.setData('text/plain',t.id)}
   onDragOver={e=>e.preventDefault()} onDrop={e=>view==='board'&&drop(e,t.lane_id,t.id)}>
   <button className="card" onClick={()=>open(t)}>
    <small>{pinned(t)&&'★ '}{code(t)} · {kinds[t.kind]} {blocked.includes(t.id)&&' · Blockiert'}</small>
    <strong>{t.title}</strong>
    {parent&&<small>↳ {parent.title}</small>}
    <div className="tags">{view==='list'&&<span>{lanes.find(x=>x.id===t.lane_id)?.name}</span>}
    {labels.filter(x=>t.label_ids.includes(x.id)).map(x=><span style={{borderLeft:'4px solid '+color(x.color)}} key={x.id}>{x.name}</span>)}
    {t.priority!=='none'&&<span className={t.priority}>{priorities[t.priority]}</span>}
    {t.due_date&&<span className={t.status!=='done'&&new Date(t.due_date+'T23:59:59')<new Date()?'urgent':''}>{t.due_date.split('-').reverse().join('.')}</span>}</div>
   </button>
   {write&&view!=='archive'&&<button className="check" title="Status wechseln" onClick={()=>run('set_task_status',{id:t.id,status:t.status==='done'?'todo':'done'})}>{t.status==='done'?'✓':'○'}</button>}
  </article>
 }
 return <div className={dark?'app dark':'app'}>
 {error&&<button className="error" onClick={()=>warn('')}>{error} ×</button>}
 {!db?<form className="login stack" onSubmit={async e=>{e.preventDefault();warn('');token=(await api('login',fields(e))).token;sessionStorage.token=token;await load()}}>
 <Brand/><h2>Arbeitsbereich öffnen</h2><input autoFocus name="name" required autoComplete="username" placeholder="Benutzername"/><input type="password" autoComplete="current-password" name="password" required placeholder="Passwort"/><button className="primary">Anmelden</button></form>:<>
 <aside><Brand/><div className="row"><select aria-label="Projekt" value={project_id||''} onChange={e=>load(e.target.value)}>{options(projects.filter(x=>!x.archived))}</select>
 {admin&&<button title="Projekt anlegen" onClick={()=>adding(true)}>＋</button>}</div>
 {p&&<><nav>{Object.entries(views).filter(([k])=>admin||k!=='settings').map(([k,v])=><button key={k} className={view===k?'active':''} onClick={()=>show(k)}>{v}</button>)}</nav>
 <button onClick={()=>find(true)}>⌕ Alle Projekte · Strg K</button>
 <details open><summary>Angeheftet</summary>{tasks.filter(pinned).map(t=><button key={t.id} onClick={()=>open(t)}>★ {t.title}</button>)}</details>
 <details><summary>Module</summary>{modules.map(x=><button key={x.id} onClick={()=>{select(x.id);show('board')}}>{x.name}</button>)}</details></>}
 {p&&write&&<Inbox key={p.id} lanes={lanes} load={load}/>}
 <footer>
 <button onClick={()=>manage(true)}>{db.me.name} · {admin?'Benutzerverwaltung':'Mein Konto'}</button>
 {admin&&<details><summary>Daten & Projekte</summary>
 <button onClick={()=>download()}>Alles exportieren</button>
 {p&&<button onClick={()=>download(p.id)}>Projekt exportieren</button>}
 <label className="import">JSON importieren<input hidden type="file" accept=".json" onChange={async e=>{
 const file=e.target.files[0];e.target.value=''
 if(file&&confirm('Daten zusammenführen? Gleiche IDs werden überschrieben. Vorher wird ein Export heruntergeladen.')){
 const json=await file.text();JSON.parse(json);await download();await run('import_json',{json,mode:'merge'})
 }
 }}/></label>
 {projects.filter(x=>x.archived).map(x=><button key={x.id} onClick={()=>run('set_project_archived',{id:x.id,archived:false})}>↶ {x.name}</button>)}</details>}
 <button onClick={()=>{localStorage.dark=!dark;theme(!dark)}}>{dark?'☀ Hell':'☾ Dunkel'}</button>
 <button onClick={async()=>{await api('logout');endSession()}}>Abmelden</button>
 <div className="project-links"><small>OpenBoard Web · v{db.me.webVersion}</small>
 <a href="https://github.com/Kilowatt-W/openboard-api" target="_blank" rel="noopener noreferrer">Webprojekt ↗</a>
 <a href="https://github.com/igorsyrbu/openboard" target="_blank" rel="noopener noreferrer">Original ↗</a></div>
 </footer></aside>
 <main>{admin&&<Upstream/>}{!p?(admin?addProject:<p>Es gibt noch kein aktives Projekt.</p>):<>
 <header><div><small>{p.key}　/　{views[view].slice(2)}</small><h1>{p.name}</h1></div>
 <button onClick={()=>load()} title="Aktualisieren">↻</button>
 {write&&<button className="primary" onClick={()=>create(lanes[0]?.id)}>＋ Aufgabe</button>}</header>
 {view==='settings'?<Settings key={p.id} {...{db,run}}/>:view==='overview'?<><h2>{done} von {tasks.length} erledigt · {progress}%</h2>
 <progress value={progress} max="100"/><p>{p.notes}</p>
 {lanes.map(l=><p key={l.id}>{l.name} · {tasks.filter(t=>t.lane_id===l.id).length}</p>)}
 <h2>Als Nächstes fällig</h2>{tasks.filter(t=>t.due_date&&t.status!=='done').sort((a,b)=>a.due_date.localeCompare(b.due_date)).slice(0,8).map(card)}</>:<>
 <section className="tools"><input id="search" placeholder="Suchen   /" value={q} onChange={e=>search(e.target.value)}/>
 <select aria-label="Filter" value={filter} onChange={e=>select(e.target.value)}><option value="">Alle Aufgaben</option>
 {opts({star:'★ Angeheftet',blocked:'Blockiert',...priorities,...kinds})}
 {['labels','cycles','modules'].map(k=><optgroup key={k} label={groups[k]}>{options(db[k])}</optgroup>)}</select>
 <small>{visible.length} Treffer</small></section>
 {view==='board'?<section className="board">{lanes.map(l=>{
 const items=visible.filter(t=>t.lane_id===l.id)
 return <section className={'lane '+l.status} key={l.id} onDragOver={e=>e.preventDefault()} onDrop={e=>drop(e,l.id)}>
 <div className="row"><i/>{l.name}<small>{items.length}</small>{write&&<button onClick={()=>create(l.id)}>＋</button>}</div>
 {items.map(card)}{write&&<button onClick={()=>create(l.id)}>＋ Aufgabe hinzufügen</button>}</section>
 })}{admin&&<button onClick={()=>show('settings')}>＋ Spalte</button>}</section>:visible.length?visible.map(card):<p>Keine passenden Aufgaben.</p>}
 </>}</>}</main>
 {accounts&&<Modal close={()=>manage(false)}><Accounts me={db.me}/></Modal>}
 {projectForm&&<Modal close={()=>adding(false)}>{addProject}</Modal>}
 {finding&&<Modal close={()=>find(false)}><Finder db={db} choose={async t=>{await load(t.project_id);find(false);open(t)}}/></Modal>}
 {edit&&<Modal close={()=>open(null)}>{write?<Editor key={edit.id||'new'} {...{db,edit,run,open,create}}/>:<Reader t={edit} db={db}/>}</Modal>}
 </>}</div>
}
function Brand(){return <h2 className="brand"><b>▥</b> OpenBoard</h2>}
function Modal({close,children}){
 return <div className="veil" onMouseDown={e=>e.target===e.currentTarget&&close()}><section role="dialog" aria-modal="true" className="modal"><button className="close" onClick={close}>✕</button>{children}</section></div>
}

function Editor({db,edit:t,run,open,create}){
 const {tasks,lanes,labels,modules,cycles,p,pins}=db
 const {id}=t, task_id=id, pinned=pins.some(x=>x.item_id===id)
 const [extra,set]=state({task_history:[],time_entries:[],item_links:[]})
 const [busy,lock]=state(false)
 const others=tasks.filter(x=>x.id!==id)
 const close=()=>open(null)
 async function refresh(){
  if(id)set(Object.fromEntries(await Promise.all(['task_history','time_entries','item_links'].map(async m=>[m,await api(m,{task_id})]))))
 }
 useEffect(()=>{refresh()},[id])
 async function save(e){
  e.preventDefault()
  const data=fields(e), label_ids=new FormData(e.currentTarget).getAll('labels')
  lock(true)
  let base=t
  try{
   if(!id)base=await api('create_task',{lane_id:data.lane_id,title:data.title,at_top:false,parent_id:data.parent_id||null})
   const commit_id=data.commit_id?.trim()||null
   const task={...base,commit_id,commit_date:commit_id===base.commit_id?base.commit_date:null,title:data.title,notes:data.notes,priority:data.priority,kind:data.kind,
    module_id:data.module_id||null,cycle_id:data.cycle_id||null,due_date:data.due_date||null,parent_id:data.parent_id||null}
   if(JSON.stringify(task)!==JSON.stringify(base))await api('update_task_from',{base,task})
   if([...label_ids].sort().join()!==[...base.label_ids].sort().join())await api('set_task_labels',{task_id:base.id,label_ids})
   if(base.lane_id!==data.lane_id)await api('move_task',{id:base.id,lane_id:data.lane_id,index:0})
   await run('tasks',{project_id:p.id},close)
  }catch(err){
   if(!id&&base.id)await run('tasks',{project_id:p.id},()=>open(base))
   throw err
  }finally{lock(false)}
 }
 const running=extra.time_entries.some(x=>x.ended_at==null)
 return <>
 <h2>{id?p.key+'-'+t.number:'Neue Aufgabe'}</h2>
 {t.archived_at?<><h3>{t.title}</h3><p>{t.notes}</p><button onClick={()=>run('restore_task',{id},close)}>Wiederherstellen</button></>:<>
 <form className="stack" onSubmit={save}>
 <input required autoFocus name="title" defaultValue={t.title} placeholder="Was steht an?"/>
 <textarea name="notes" rows="5" defaultValue={t.notes} placeholder="Beschreibung und Notizen"/>
 <div className="grid">
 <label>Spalte<select name="lane_id" defaultValue={t.lane_id}>{options(lanes)}</select></label>
 <label>Fällig am<input type="date" name="due_date" defaultValue={t.due_date||''}/></label>
 <label>Typ<select name="kind" defaultValue={t.kind}>{opts(kinds)}</select></label>
 <label>Priorität<select name="priority" defaultValue={t.priority}>{opts(priorities)}</select></label>
 <label>Modul<select name="module_id" defaultValue={t.module_id||''}><option value="">–</option>{options(modules)}</select></label>
 <label>Zyklus<select name="cycle_id" defaultValue={t.cycle_id||''}><option value="">–</option>{options(cycles)}</select></label>
 </div>
 <label>Git-Commit {t.commit_date}<input name="commit_id" placeholder="Optional · Commit-ID" defaultValue={t.commit_id||""}/></label>
 <label>Übergeordnete Aufgabe<select name="parent_id" defaultValue={t.parent_id||''}><option value="">–</option>{others.map(x=><option key={x.id} value={x.id}>{x.title}</option>)}</select></label>
 <div>{labels.map(x=><label key={x.id}><input type="checkbox" name="labels" value={x.id} defaultChecked={t.label_ids.includes(x.id)}/> {x.name}　</label>)}</div>
 <button disabled={busy} className="primary">Speichern</button>
 </form>
 {id&&<>
 <div className="tools"><button onClick={()=>run(pinned?'unpin_item':'pin_item',{kind:'task',item_id:id})}>{pinned?'★ Lösen':'☆ Anheften'}</button>
 <button onClick={()=>create(t.lane_id,id)}>＋ Unteraufgabe</button>
 <button onClick={()=>run('archive_task',{id},close)}>Archivieren</button></div>
 {others.filter(x=>x.parent_id===id).map(x=><button key={x.id} onClick={()=>open(x)}>↳ {x.title}</button>)}
 <details><summary>Verknüpfungen ({extra.item_links.length})</summary>
 {extra.item_links.map(x=><p key={x.id}>{x.source_item===id?'→':'←'} {x.kind} · {others.find(y=>[x.target_item,x.source_item].includes(y.id))?.title||x.target_ref}<button onClick={()=>run('delete_item_link',{id:x.id},refresh)}>×</button></p>)}
 <form className="tools" onSubmit={e=>{e.preventDefault();run('create_item_link',{source_item:id,target_ref:null,...fields(e)},refresh)}}>
 <select name="kind">{opts({blocks:'Blockiert',relates:'Gehört zu'})}</select>
 <select required name="target_item">{others.map(x=><option key={x.id} value={x.id}>{x.title}</option>)}</select><button>＋</button></form></details>
 <details><summary>Zeit · {Math.round(extra.time_entries.reduce((s,x)=>s+x.seconds,0)/60)} min {running&&'● läuft'}</summary>
 <button onClick={()=>run(running?'stop_timer':'start_timer',{task_id,note:''},refresh)}>{running?'■ Stoppen':'▶ Starten'}</button>
 <form className="tools" onSubmit={e=>{e.preventDefault();const f=fields(e);run('log_time',{task_id,seconds:Number(f.minutes)*60,note:f.note},refresh)}}>
 <input required type="number" name="minutes" min="1" placeholder="Minuten"/><input name="note" placeholder="Notiz"/><button>Buchen</button></form>
 {extra.time_entries.map(x=><p key={x.id}>{date(x.started_at)} · {x.seconds}s {x.note} <button onClick={()=>confirm('Eintrag löschen?')&&run('delete_time_entry',{id:x.id},refresh)}>×</button></p>)}</details>
 </>}</>}
 {id&&<><Attachments id={id} write={!t.archived_at}/><details><summary>Verlauf ({extra.task_history.length})</summary>{extra.task_history.map((x,i)=><p key={i}><small>{date(x.at)} · {x.actor} · {x.field}</small><br/>{x.old_value} → {x.new_value}</p>)}</details>
 <button className="urgent" onClick={()=>confirm('Aufgabe endgültig löschen?')&&run('delete_task',{id},close)}>Endgültig löschen</button></>}
 </>
}

function Repository({project_id}){
 const [folder,set]=state(''),[note,info]=state('')
 useEffect(()=>{api('project_repository',{project_id}).then(path=>set(path.split('/').pop()))},[project_id])
 return <details><summary>Git-Repository</summary>
 <p>Ordner im schreibgeschützten Verzeichnis /repos. Zum Trennen das Feld leeren.</p>
 <form className="tools" onSubmit={async e=>{
  e.preventDefault()
  await api('set_project_repository',{project_id,folder});info('Gespeichert')
 }}><input placeholder="Ordnername" value={folder} onChange={e=>{set(e.target.value);info('')}}/><button>Verknüpfung speichern</button></form>{note}</details>
}
function Settings({db,run}){
 const {p,lanes}=db
 return <section className="settings">
 <form className="stack" onSubmit={e=>{e.preventDefault();run('update_project',{project:{...p,...fields(e)}})}}>
 <input required name="name" defaultValue={p.name}/><textarea name="notes" placeholder="Projektbeschreibung" defaultValue={p.notes}/>
 <button className="primary">Projekt speichern</button></form>
 <Repository project_id={p.id}/>
 {Object.entries(groups).map(([k,name])=>{
 const type=k.slice(0,-1)
 return <details key={k} open><summary>{name}</summary>
 {db[k].map((x,i)=><div className="row" key={x.id}><span>{x.name} {x.start_date&&x.start_date+' – '+x.end_date}</span>
 {k==='lanes'&&i>1&&<button title="Nach links" onClick={()=>run('move_lane',{id:x.id,index:i-1})}>←</button>}
 <button onClick={()=>{
 const name=prompt('Neuer Name',x.name)
 if(name)k==='lanes'?run('rename_lane',{id:x.id,name}):run('update_'+type,{[type]:{...x,name}})
 }}>Umbenennen</button>
 {x.status!=='backlog'&&<button onClick={()=>confirm(x.name+' löschen? '+(k==='lanes'?'Aufgaben wandern ins Backlog.':''))&&run('delete_'+type,{id:x.id,move_tasks_to:lanes[0].id})}>×</button>}</div>)}
 <form className="tools" onSubmit={e=>{
 e.preventDefault();const form=e.currentTarget
 run('create_'+type,{project_id:p.id,description:'',...fields(e)},()=>form.reset())
 }}>
 <input name="name" required placeholder="Name"/>
 {k==='labels'&&<input type="color" name="color" defaultValue="#7261cb"/>}
 {k==='modules'&&<input name="description" placeholder="Beschreibung"/>}
 {k==='cycles'&&<><input type="date" required name="start_date"/><input type="date" required name="end_date"/></>}
 {k==='lanes'&&<select name="status">{opts({todo:'Offen',doing:'In Arbeit',done:'Erledigt'})}</select>}
 <button>＋ Hinzufügen</button></form></details>
 })}
 <button className="urgent" onClick={()=>confirm('Projekt archivieren?')&&run('set_project_archived',{id:p.id,archived:true})}>Projekt archivieren</button>
 </section>
}
function Finder({db,choose}){
 const [query,type]=state(''),[results,set]=state([])
 useEffect(()=>{
  let active=true
  const timer=setTimeout(async()=>{
   const value=query.trim()?await api('search_tasks',{query,limit:80}):[]
   if(active)set(value)
  },180)
  return ()=>{active=false;clearTimeout(timer)}
 },[query])
 return <><h2>Projektübergreifende Suche</h2>
 <input autoFocus placeholder="Titel, ID, Notizen …" value={query} onChange={e=>type(e.target.value)}/>
 {results.map(t=>{
 const p=db.projects.find(x=>x.id===t.project_id&&!x.archived)
 return p&&<button className="card" key={t.id} onClick={()=>choose(t)}><small>{p.name} · {p.key}-{t.number}</small>{t.title}</button>
 })}</>
}
createRoot(document.getElementById('root')).render(<App/>)
