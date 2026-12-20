import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
const code=readFileSync('entry/src/main/ets/upgrade/LegacyCache.ets','utf8').replace(/^import .*$/gm,'')
const build=Function('preferences','fs',stripTypeScriptTypes(code).replaceAll('export ','')+';return legacyCache')
test('cache cleanup protects downloads, unrelated keys, links and paths outside cache',async()=>{
  const rows={song_cache:{},song_downloads:{a:JSON.stringify({path:'/cache/saved.mp3'})},response_cache:{_cache_1:'x',_created__cache_1:'1',_exp__cache_1:'2',other:'keep'}}
  for(const [id,path] of ['/cache/x.mp3','/cache/saved.mp3','/cache/../x.mp3','/cache/link.mp3','/data/a.mp3','/cache/x.json'].entries()){
    rows.song_cache['cache_'+(id+1)+'_source']=JSON.stringify({song:{id:id+1},path})
  }
  const deleted=[]
  const clean=build({getPreferences:async(ctx,{name})=>({getAll:async()=>rows[name],delete:async k=>delete rows[name][k],flush:async()=>{}})},
    {access:async()=>true,lstat:async path=>({isFile:()=>!path.includes('link')}),unlink:async path=>deleted.push(path)})
  const ctx={cacheDir:'/cache'}
  await clean(ctx,true,false)
  assert.deepEqual(deleted,[])
  await clean(ctx,true,true)
  assert.deepEqual(deleted,['/cache/x.mp3'])
  assert.equal(Object.keys(rows.song_cache).length,5)
  await clean(ctx,false,true)
  assert.deepEqual(rows.response_cache,{other:'keep'})
})
