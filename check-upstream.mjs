import {readFileSync} from 'node:fs'
import {spawnSync} from 'node:child_process'
const file=readFileSync('Dockerfile','utf8')
const pinned=/^ARG CORE_REV=([0-9a-f]{40})$/m.exec(file)?.[1]
if(!pinned)throw Error('CORE_REV fehlt')
const repo='igorsyrbu/openboard'
const response=await fetch('https://api.github.com/repos/'+repo+'/commits/main',{headers:{'user-agent':'OpenBoard-Web-Check'}})
if(!response.ok)throw Error('GitHub HTTP '+response.status)
const {sha}=await response.json()
if(!/^[a-f0-9]{40}$/.test(sha))throw Error('GitHub-Antwort ungültig')
console.log('Aktiv',pinned,'\nUpstream',sha)
if(sha!==pinned)console.log('https://github.com/'+repo+'/compare/'+pinned+'...'+sha)
const methods=readFileSync('main.rs','utf8').match(/const METHODS: &str = "([^"]+)"/)[1].trim().split(/\s+/)
for(const revision of new Set([pinned,sha])){
 const url='https://raw.githubusercontent.com/'+repo+'/'+revision+'/core/src/ffi.rs'
 const response=await fetch(url)
 if(!response.ok)throw Error('Schnittstelle nicht abrufbar: '+response.status)
 const code=await response.text()
 const missing=methods.filter(m=>!code.includes('"'+m+'" =>'))
 console.log(revision.slice(0,8),methods.length,'Methodennamen geprüft. Fehlend:',missing.join(', ')||'keine')
 if(missing.length)process.exitCode=1
}
if(process.argv.includes('--test')){
 const r=spawnSync('docker',['build','--build-arg','CORE_REV='+sha,'-t','openboard-candidate:'+sha,'.'],{stdio:'inherit'})
 if(r.status!==0)throw Error('Kandidaten-Build fehlgeschlagen')
 console.log('Nur Testimage gebaut. Produktiver Stand unverändert.')
}
