import test, {before, after} from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import {spawn, spawnSync} from 'node:child_process';
import {createServer} from 'node:net';
import {fileURLToPath} from 'node:url';
import {dirname, join, resolve} from 'node:path';
import {readFileSync, writeFileSync, appendFileSync, mkdirSync, readdirSync,
  copyFileSync, existsSync} from 'node:fs';
import {setTimeout as delay} from 'node:timers/promises';

const here=dirname(fileURLToPath(import.meta.url));
const require=createRequire(import.meta.url);
const {domainTask}=require('./pb_hooks/gsd_library_helpers.js');
const mode=process.env.GSD_LIBRARY_TEST_MODE??'all';
assert.ok(['module','pocketbase','all'].includes(mode),'Select module, pocketbase or all');
const start='2026-12-04T12:00:00.125Z',version='2026-12-04T12:05:00.000Z';
const disposed='2026-12-04T12:10:00.000Z',startMillis=Date.parse(start);
const rich='{"version":1,"content":[{"type":"text","text":"Keep authored Hebrew אבג é 😀"}],"state":{"choice":"original"}}';
const notes='דקות קודמות\nKeep é 😀 exactly';
const digest=bytes=>createHash('sha256').update(bytes).digest('hex');
const writeJSON=(path,value)=>writeFileSync(path,JSON.stringify(value,null,2)+'\n',{flag:'wx',mode:0o600});
const has=(value,key)=>Object.prototype.hasOwnProperty.call(value,key);
const deepFreeze=value=>{
  if(value&&typeof value==='object'){Object.freeze(value);for(const child of Object.values(value))deepFreeze(child);}
  return value;
};
const wire=entries=>({
  task_id:'library-timer-task',title:'משימה לארכיון',description:'Keep authored description\nשורה שנייה',
  urgent:true,important:false,completed:true,completed_at:version,
  client_created_at:start,client_updated_at:version,recurrence:'none',
  tags:['בית','é','😀'],subtasks:[{id:'sub-original',title:'שלב',completed:false}],
  dependencies:['prerequisite-original'],notification_enabled:false,notification_sent:true,
  notify_before:10,estimated_minutes:20,time_spent:7,time_entries:entries,rich_content:rich
});
const entry=(id,minutes=7,extra={})=>({id,startedAt:start,minutes,notes,...extra});
const assertClosed=(value,minutes=7,begin=startMillis)=>{
  assert.equal(value.startedAt,begin);
  assert.equal(value.endedAt,begin+minutes*60000,'Legacy minutes must survive as a closed interval');
  assert.equal(has(value,'endedAt'),true,'A historical interval must not become a running interval');
};

if(mode!=='pocketbase'){
  test('module treats explicit null and omitted legacy ends as the same closed history',()=>{
    const omitted=deepFreeze(wire([entry('legacy')]));
    const explicit=deepFreeze(wire([entry('legacy',7,{endedAt:null})]));
    const before=[JSON.stringify(omitted),JSON.stringify(explicit)];
    const a=domainTask(omitted),b=domainTask(explicit);
    assertClosed(a.timeEntries[0]);assertClosed(b.timeEntries[0]);
    assert.deepEqual(b,a);
    assert.deepEqual([JSON.stringify(omitted),JSON.stringify(explicit)],before);
    assert.equal(b.richContent,rich);assert.equal(b.timeEntries[0].notes,notes);
  });
  test('module preserves zero-minute and fractional-start null history without opening it',()=>{
    const source=deepFreeze(wire([entry('zero',0,{endedAt:null}),entry('fraction',7,{endedAt:null})]));
    const before=JSON.stringify(source),result=domainTask(source);
    assertClosed(result.timeEntries[0],0);
    assertClosed(result.timeEntries[1],7);
    assert.deepEqual(result.timeEntries.map(x=>x.id),['zero','fraction']);
    assert.equal(JSON.stringify(source),before);
  });
  test('module retains exact-ended and explicit-running forms and all unrelated authored values',()=>{
    const exact='2026-12-04T12:01:32.625Z';
    const source=deepFreeze(wire([entry('old',3),entry('exact',99,{endedAt:exact}),entry('running',0,{endedAt:''})]));
    const before=JSON.stringify(source),result=domainTask(source);
    assertClosed(result.timeEntries[0],3);
    assert.equal(result.timeEntries[1].endedAt,Date.parse(exact));
    assert.equal(has(result.timeEntries[2],'endedAt'),false);
    assert.deepEqual(result.timeEntries.map(x=>x.id),['old','exact','running']);
    for(const item of result.timeEntries)assert.equal(item.notes,notes);
    assert.equal(result.title,source.title);assert.equal(result.description,source.description);
    assert.deepEqual(result.tags,source.tags);assert.deepEqual(result.subtasks,source.subtasks);
    assert.deepEqual(result.dependencies,source.dependencies);
    assert.equal(result.timeSpent,7);assert.equal(result.completed,true);
    assert.equal(result.richContent,rich);
    assert.equal(JSON.stringify(source),before);
  });
  test('module keeps empty history and original optional-field representation',()=>{
    for(const value of [undefined,null,[]]){
      const source=wire(value);if(value===undefined)delete source.time_entries;
      const result=domainTask(deepFreeze(source));assert.deepEqual(result.timeEntries,[]);
      assert.equal(result.richContent,rich);assert.equal(result.createdAt,startMillis);
      assert.equal(result.updatedAt,Date.parse(version));
    }
    const source=wire([]);delete source.rich_content;
    assert.equal(has(domainTask(source),'richContent'),false);
  });
}

async function freePort(){
  const server=createServer();
  await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve);});
  const port=server.address().port;
  await new Promise((resolve,reject)=>server.close(error=>error?reject(error):resolve()));
  return port;
}
function sourceFiles(){
  const out={};
  for(const dir of ['pb_hooks','pb_migrations'])
    for(const name of readdirSync(join(here,dir)).sort())
      if(name.endsWith('.js'))out[dir+'/'+name]=digest(readFileSync(join(here,dir,name)));
  return out;
}
function pocketbaseFixture(){
  const binary=resolve(process.env.GSD_POCKETBASE_BIN??'');
  assert.ok(process.env.GSD_POCKETBASE_BIN,'Provide the original synthetic PocketBase binary explicitly');
  assert.ok(process.env.GSD_LIBRARY_EVIDENCE_DIR,'Provide a new private evidence directory');
  const root=join(resolve(process.env.GSD_LIBRARY_EVIDENCE_DIR),'pocketbase');
  assert.equal(existsSync(root),false,'Never reuse an existing PocketBase data directory');
  mkdirSync(root,{recursive:true,mode:0o700});
  const binarySHA=digest(readFileSync(binary)),sources=sourceFiles();
  if(process.env.GSD_POCKETBASE_SHA256)assert.equal(binarySHA,process.env.GSD_POCKETBASE_SHA256);
  for(const dir of ['pb_hooks','pb_migrations']){
    mkdirSync(join(root,dir),{mode:0o700});
    for(const name of readdirSync(join(here,dir)).sort())
      if(name.endsWith('.js'))copyFileSync(join(here,dir,name),join(root,dir,name));
  }
  const copiedSources=()=>Object.fromEntries(Object.keys(sources).map(name=>[name,digest(readFileSync(join(root,name)))]));
  assert.deepEqual(copiedSources(),sources);
  const versionRun=spawnSync(binary,['--version'],{encoding:'utf8',timeout:10000,env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
  assert.equal(versionRun.status,0,'Original PocketBase version command must terminate');
  let child,closed=false,closePromise,port,pending='',counter=0,closedByFixture=false;
  const signals=[],childErrors=[],output=join(root,'pocketbase.log'),requests=[];
  writeFileSync(output,'',{flag:'wx',mode:0o600});
  const safeLine=line=>line.toLowerCase().includes('/pbinstall/')?'[Local bootstrap credential omitted]\n':line+'\n';
  const recordOutput=chunk=>{
    pending+=chunk.toString('utf8');const lines=pending.split('\n');pending=lines.pop();
    for(const line of lines)appendFileSync(output,safeLine(line));
  };
  const request=async(method,path,expected,body,account)=>{
    const headers={'Accept':'application/json','Content-Type':'application/json'};
    if(account)headers.Authorization=account.token;
    const response=await fetch('http://127.0.0.1:'+port+path,{
      method,headers,body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(14000)
    });
    const raw=await response.text(),value=raw?JSON.parse(raw):null;
    requests.push({method,path,status:response.status});
    assert.ok([expected].flat().includes(response.status),
      method+' '+path+': expected '+expected+', got '+response.status+' '+String(value?.message??''));
    return value;
  };
  const f={root,binarySHA,sources,requests,
    async start(){
      port=await freePort();
      const args=['serve','--http=127.0.0.1:'+port,'--dir='+join(root,'data'),
        '--hooksDir='+join(root,'pb_hooks'),'--migrationsDir='+join(root,'pb_migrations')];
      writeJSON(join(root,'start.json'),{binary,binarySHA,version:versionRun.stdout.trim(),sources,port,args,
        sourceMode:mode,privateData:true,production:false});
      child=spawn(binary,args,{cwd:root,env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'},stdio:['ignore','pipe','pipe']});
      closePromise=new Promise(resolve=>{
        child.on('error',error=>{childErrors.push(String(error));});
        child.once('close',(code,signal)=>{closed=true;resolve({code,signal});});
      });
      child.stdout.on('data',recordOutput);child.stderr.on('data',recordOutput);
      const deadline=Date.now()+12000;let healthy=false;
      while(Date.now()<deadline&&!closed){
        try{
          const response=await fetch('http://127.0.0.1:'+port+'/api/health',{signal:AbortSignal.timeout(500)});
          if(response.status===200){await response.text();healthy=true;break;}
          await response.arrayBuffer();
        }catch{}
        await delay(50);
      }
      assert.equal(healthy,true,'Private original PocketBase must become healthy within its original startup budget');
      const account=async(label)=>{
        const password='Synthetic-library-timer-'+label+'-Password1!';
        const email='library-timer-'+label+'@example.invalid';
        await request('POST','/api/collections/users/records',[200,201],
          {email,password,passwordConfirm:password,display_name:'Synthetic library timer'});
        const auth=await request('POST','/api/collections/users/auth-with-password',200,{identity:email,password});
        assert.equal(typeof auth.token,'string');
        return {id:auth.record.id,token:auth.token};
      };
      f.owner=await account('owner');f.foreign=await account('foreign');
    },
    async close(){
      if(closedByFixture)return;
      closedByFixture=true;let result=null;
      if(child){
        if(!closed){signals.push('SIGTERM_OWN_POCKETBASE');child.kill('SIGTERM');}
        result=await Promise.race([closePromise,delay(3000).then(()=>null)]);
        if(!result&&!closed){signals.push('SIGKILL_OWN_POCKETBASE');child.kill('SIGKILL');}
        if(!result)result=await Promise.race([closePromise,delay(3000).then(()=>null)]);
      }
      if(pending)appendFileSync(output,safeLine(pending));pending='';
      writeJSON(join(root,'closure.json'),{pid:child?.pid??null,result,closed,signals,childErrors,requests,
        binarySHAAfter:digest(readFileSync(binary)),sourceAfter:sourceFiles(),copiedSourceAfter:copiedSources()});
      assert.ok(!child||closed,'Owned PocketBase process must be reaped');
      assert.deepEqual(childErrors,[],'Owned PocketBase emitted an unexpected error');
      assert.equal(signals.includes('SIGKILL_OWN_POCKETBASE'),false,'Unexpected forced cleanup cannot count as a passing fixture');
      assert.equal(digest(readFileSync(binary)),binarySHA);
      assert.deepEqual(sourceFiles(),sources);assert.deepEqual(copiedSources(),sources);
    },
    async seed(entries,extra={}){
      const data={...wire(entries),owner:f.owner.id,task_id:'library-case-'+(++counter),
        device_id:'synthetic_library_timer',...extra};
      const created=await request('POST','/api/collections/tasks/records',[200,201],data,f.owner);
      const stored=await request('GET','/api/collections/tasks/records/'+created.id,200,undefined,f.owner);
      assert.deepEqual(stored.time_entries,entries,'PocketBase must preserve the actual null/omitted/exact wire form');
      return stored;
    },
    request,
    async library(id,kind,account=f.owner){
      const query=new URLSearchParams({filter:'entity_id = "'+id+'" && kind = "'+kind+'"',perPage:'20'});
      const page=await request('GET','/api/collections/gsd_library/records?'+query,200,undefined,account);
      return page.items;
    },
    async dispose(row,kind,account=f.owner,expected=version,status=204){
      return request('DELETE','/api/gsd/tasks/'+row.id,status,
        {expected_version:expected,disposition:kind,deleted_at:disposed},account);
    },
    async archived(row,kind){
      await f.dispose(row,kind);
      await request('GET','/api/collections/tasks/records/'+row.id,404,undefined,f.owner);
      const rows=await f.library(row.task_id,kind);assert.equal(rows.length,1);
      const record=rows[0],payload=JSON.parse(record.payload);
      assert.equal(record.deleted,false);assert.equal(record.client_updated_at,disposed);
      assert.equal(record.entity_id,row.task_id);assert.equal(record.kind,kind);
      assert.equal(payload.id,row.task_id);assert.equal(payload.title,row.title);
      assert.equal(payload.description,row.description);assert.equal(payload.richContent,rich);
      assert.equal(payload.completed,row.completed);assert.equal(payload.timeSpent,row.time_spent);
      assert.deepEqual(payload.tags,row.tags);assert.deepEqual(payload.subtasks,row.subtasks);
      assert.deepEqual(payload.dependencies,row.dependencies);
      assert.deepEqual(await f.library(row.task_id,kind,f.foreign),[]);
      await request('GET','/api/collections/gsd_library/records/'+record.id,404,undefined,f.foreign);
      return payload;
    }
  };
  return f;
}

if(mode!=='module'){
  let f;
  before(async()=>{
    f=pocketbaseFixture();
    try{await f.start();}catch(error){await f.close();throw error;}
  });
  after(async()=>{if(f)await f.close();});
  for(const kind of ['archive','trash']){
    test('PocketBase '+kind+' preserves paired omitted and explicit-null minute-only history',async()=>{
      for(const form of ['omitted','null']){
        const raw=entry('legacy',7,form==='null'?{endedAt:null}:{});
        const row=await f.seed([raw]),result=await f.archived(row,kind);
        assert.equal(result.timeEntries.length,1);assertClosed(result.timeEntries[0]);
        assert.equal(result.timeEntries[0].notes,notes);assert.equal(result.timeEntries[0].id,'legacy');
      }
    });
  }
  test('PocketBase retains exact-ended and running history without changing interval order or notes',async()=>{
    const exact='2026-12-04T12:01:32.625Z';
    const row=await f.seed([entry('old',3),entry('exact',99,{endedAt:exact}),entry('running',0,{endedAt:''})]);
    const result=await f.archived(row,'archive');
    assertClosed(result.timeEntries[0],3);assert.equal(result.timeEntries[1].endedAt,Date.parse(exact));
    assert.equal(has(result.timeEntries[2],'endedAt'),false);
    assert.deepEqual(result.timeEntries.map(x=>x.id),['old','exact','running']);
    for(const item of result.timeEntries)assert.equal(item.notes,notes);
  });
  test('PocketBase foreign and stale-version refusals preserve the live wire row and both library collections',async()=>{
    const row=await f.seed([entry('closed',7,{endedAt:null})]);
    await f.dispose(row,'archive',f.foreign,version,404);
    await f.dispose(row,'trash',f.owner,'2026-12-04T12:04:59.000Z',412);
    assert.deepEqual(await f.request('GET','/api/collections/tasks/records/'+row.id,200,undefined,f.owner),row);
    assert.deepEqual(await f.library(row.task_id,'archive'),[]);
    assert.deepEqual(await f.library(row.task_id,'trash'),[]);
  });
  test('PocketBase explicit erase retains its original absence of archive and trash payloads',async()=>{
    const row=await f.seed([entry('closed',7,{endedAt:null})]);
    await f.dispose(row,'erase');
    await f.request('GET','/api/collections/tasks/records/'+row.id,404,undefined,f.owner);
    assert.deepEqual(await f.library(row.task_id,'archive'),[]);
    assert.deepEqual(await f.library(row.task_id,'trash'),[]);
  });
}
