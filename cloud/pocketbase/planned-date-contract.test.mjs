import test, {before, after} from 'node:test';
import {nextRecurringTask} from '../gateway/task-domain.mjs';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {createHash,randomBytes} from 'node:crypto';
import {createGateway} from '../gateway/server.mjs';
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
const mode=process.env.GSD_PLANNED_TEST_MODE??'all';
assert.ok(['module','pocketbase','mcp','all'].includes(mode),'Select module, pocketbase, mcp or all');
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
  assert.ok(process.env.GSD_PLANNED_EVIDENCE_DIR,'Provide a new private evidence directory');
  const root=join(resolve(process.env.GSD_PLANNED_EVIDENCE_DIR),'pocketbase');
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
  const request=async(method,path,expected,body,account,extraHeaders={})=>{
    const headers={'Accept':'application/json','Content-Type':'application/json'};
    if(account)headers.Authorization=account.token;
    Object.assign(headers,extraHeaders);
    const response=await fetch('http://127.0.0.1:'+port+path,{
      method,headers,body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(14000)
    });
    const raw=await response.text(),value=raw?JSON.parse(raw):null;
    requests.push({method,path,status:response.status});
    assert.ok([expected].flat().includes(response.status),
      method+' '+path+': expected '+expected+', got '+response.status+' '+String(value?.message??''));
    return value;
  };
  const f={root,binarySHA,sources,requests,get origin(){return 'http://127.0.0.1:'+port;},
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

const plan='2026-12-05T08:45:30.125Z',planMillis=Date.parse(plan);
const nextVersion='2026-12-04T12:20:00.000Z';
const newerVersion='2026-12-04T12:30:00.000Z';
const withoutPlan=value=>{const copy=structuredClone(value);delete copy.plannedDate;return copy;};

if(mode==='module'||mode==='all'){
  const storageSentinel=Date.parse('0001-01-01T00:00:00.000Z');
  test('storage sentinel module refuses wire equivalents of the empty Go instant',()=>{
    for(const value of ['0001-01-01T00:00:00.000Z','0001-01-01T02:00:00.000+02:00'])
      assert.throws(()=>domainTask({...wire([]),planned_date:value}),undefined,value);
  });
  test('storage sentinel module refuses numeric values that serialize to the empty Go instant',()=>{
    const {domainPlanning}=require('./pb_hooks/gsd_library_helpers.js');
    for(const value of [storageSentinel,storageSentinel-0.01])
      assert.throws(()=>domainPlanning({plannedDate:value}),undefined,String(value));
  });
  // Added after independent review: keep the original 21 cases unchanged.
  for(const [label,invalid] of [
    ['impossible day','2026-02-30T12:00:00.000Z'],
    ['end-of-day hour','2026-12-04T24:00:00.000Z']
  ]){
    test('civil boundary module refuses '+label,()=>{
      assert.throws(()=>domainTask({...wire([]),planned_date:invalid}),undefined,invalid);
    });
  }
  test('civil boundary module retains valid leap days and offsets',()=>{
    for(const value of ['2024-02-29T23:59:59.999Z','2000-02-29 01:02:03.125+0230',
      '2026-04-30T23:59:59.125-03:30','0000-02-29T12:00:00.000Z'])
      assert.equal(domainTask({...wire([]),planned_date:value}).plannedDate,Date.parse(value));
  });
  test('domain conversion distinguishes unread, explicit clear and represented planning',()=>{
    const base=wire([entry('legacy',7,{endedAt:null})]);
    const original=domainTask(base);
    assert.equal(has(original,'plannedDate'),false);
    for(const value of [null,'',plan]){
      const row=deepFreeze({...base,planned_date:value});
      const result=domainTask(row);
      assert.equal(has(result,'plannedDate'),true);
      assert.equal(result.plannedDate,value===plan?planMillis:null);
      assert.deepEqual(withoutPlan(result),original);
      assert.equal(row.planned_date,value);
    }
  });
  test('domain conversion refuses invalid represented planning without inventing a clear',()=>{
    for(const planned_date of ['bad-date','+010000-01-01T00:00:00.000Z',123,true,{}])
      assert.throws(()=>domainTask({...wire([]),planned_date}),undefined,String(planned_date));
  });
  test('recurrence advances planning independently through the original calendar arithmetic',()=>{
    for(const [recurrence,expected] of [['daily','2026-02-01T08:45:30.125Z'],
      ['weekly','2026-02-07T08:45:30.125Z'],['monthly','2026-02-28T08:45:30.125Z']]){
      const base={...wire([]),recurrence,due_date:'2026-03-30T09:00:00.000Z'};
      const control=nextRecurringTask(base,nextVersion,()=> 'same-successor');
      const row=deepFreeze({...base,planned_date:'2026-01-31T08:45:30.125Z'});
      const next=nextRecurringTask(row,nextVersion,()=> 'same-successor');
      assert.equal(next.planned_date,expected);
      const copy={...next};delete copy.planned_date;assert.deepEqual(copy,control);
      assert.equal(row.planned_date,'2026-01-31T08:45:30.125Z');
    }
  });
  test('recurrence retains unread and clear presence and refuses unrepresentable successors',()=>{
    const base={...wire([]),recurrence:'monthly'};
    assert.equal(has(nextRecurringTask(base,nextVersion,()=> 'new-task'),'planned_date'),false);
    assert.equal(nextRecurringTask({...base,planned_date:''},nextVersion,()=> 'new-task').planned_date,'');
    assert.throws(()=>nextRecurringTask({...base,planned_date:'9999-12-31T08:00:00.000Z'},nextVersion,()=> 'new-task'));
    assert.equal(nextRecurringTask({...base,recurrence:'none',planned_date:plan},nextVersion,()=> 'unused'),null);
  });
}

if(mode==='pocketbase'||mode==='all'){
  let f,serial=0;
  before(async()=>{f=pocketbaseFixture();try{await f.start();}catch(error){await f.close();throw error;}});
  after(async()=>{if(f)await f.close();});
  const get=row=>f.request('GET','/api/collections/tasks/records/'+row.id,200,undefined,f.owner);
  const patch=(row,data,expected=row.client_updated_at,status=204,account=f.owner)=>
    f.request('PATCH','/api/gsd/tasks/'+row.id,status,{expected_version:expected,data},account);
  const payloadFor=(id,extra={})=>({...domainTask(wire([])),id,...extra});
  const put=(id,kind,payload,expected='',stamp=nextVersion,status=204,deleted=false,account=f.owner)=>
    f.request('PUT','/api/gsd/library/'+kind+'/'+id,status,
      {expected_version:expected,client_updated_at:stamp,payload:JSON.stringify(payload),deleted},account);
  const libraryPayload=async(id,kind)=>{
    const rows=await f.library(id,kind);assert.equal(rows.length,1);return JSON.parse(rows[0].payload);
  };
  const assertDate=(row,value)=>{
    assert.equal(has(row,'planned_date'),true,'The original record API must expose the canonical field');
    if(value===null)assert.equal(row.planned_date,'');else assert.equal(Date.parse(row.planned_date),value);
  };
  const seed=(extra={})=>f.seed([entry('kept',7,{endedAt:null})],{planned_date:plan,...extra});
  const create=(id,extra={},account=f.owner,headers={})=>f.request('POST','/api/collections/tasks/records',[200,201],
    {...wire([]),owner:account.id,task_id:id,device_id:'synthetic_planning',client_updated_at:newerVersion,...extra},account,headers);

  // Exercise actual optional DateField coercion, with the original hooks and decoder.
  for(const [label,invalid] of [
    ['impossible day','2026-02-30T12:00:00.000Z'],
    ['end-of-day hour','2026-12-04T24:00:00.000Z']
  ]){
    test('civil boundary PocketBase create refuses '+label+' without a row',async()=>{
      const id='invalid-civil-'+(++serial);
      await f.request('POST','/api/collections/tasks/records',[200,201,400],
        {...wire([]),owner:f.owner.id,task_id:id,planned_date:invalid},f.owner);
      const status=f.requests.at(-1).status;
      const query=new URLSearchParams({filter:'task_id = "'+id+'"'});
      const page=await f.request('GET','/api/collections/tasks/records?'+query,200,undefined,f.owner);
      assert.deepEqual({status,rows:page.items.map(row=>({task_id:row.task_id,planned_date:row.planned_date}))},
        {status:400,rows:[]},invalid);
    });
    test('civil boundary PocketBase guarded update refuses '+label+' atomically',async()=>{
      const row=await seed();
      await patch(row,{title:'must-not-commit',planned_date:invalid,client_updated_at:nextVersion},
        row.client_updated_at,[204,400]);
      const status=f.requests.at(-1).status;
      assert.deepEqual({status,row:await get(row)},{status:400,row},invalid);
    });
  }
  test('civil boundary PocketBase retains valid leap days and offsets',async()=>{
    for(const value of ['2024-02-29T23:59:59.999Z','2000-02-29 01:02:03.125+0230',
      '2026-04-30T23:59:59.125-03:30']){
      const row=await seed({planned_date:value});assertDate(row,Date.parse(value));
      await patch(row,{planned_date:value,client_updated_at:nextVersion});
      assertDate(await get(row),Date.parse(value));
    }
  });

  const storageSentinel=Date.parse('0001-01-01T00:00:00.000Z');
  test('storage sentinel PocketBase create refuses a represented value without a row',async()=>{
    for(const value of ['0001-01-01T00:00:00.000Z','0001-01-01T02:00:00.000+02:00']){
      const id='invalid-sentinel-'+(++serial);
      await f.request('POST','/api/collections/tasks/records',[200,201,400],
        {...wire([]),owner:f.owner.id,task_id:id,planned_date:value},f.owner);
      const status=f.requests.at(-1).status;
      const query=new URLSearchParams({filter:'task_id = "'+id+'"'});
      const page=await f.request('GET','/api/collections/tasks/records?'+query,200,undefined,f.owner);
      assert.deepEqual({status,rows:page.items.map(row=>({task_id:row.task_id,planned_date:row.planned_date}))},
        {status:400,rows:[]},value);
    }
  });
  test('storage sentinel PocketBase guarded update refuses a represented value atomically',async()=>{
    for(const value of ['0001-01-01T00:00:00.000Z','0001-01-01T02:00:00.000+02:00']){
      const row=await seed();
      await patch(row,{title:'must-not-commit',planned_date:value,client_updated_at:nextVersion},
        row.client_updated_at,[204,400]);
      const status=f.requests.at(-1).status;
      assert.deepEqual({status,row:await get(row)},{status:400,row},value);
    }
  });
  for(const kind of ['archive','trash']){
    test('storage sentinel PocketBase '+kind+' refuses an unrepresentable payload before live deletion',async()=>{
      const row=await seed();
      await put(row.task_id,kind,payloadFor(row.task_id,{plannedDate:storageSentinel}),
        '',nextVersion,[204,400]);
      const status=f.requests.at(-1).status;
      const current=await f.request('GET','/api/collections/tasks/records/'+row.id,[200,404],undefined,f.owner);
      const rows=await f.library(row.task_id,kind);
      assert.deepEqual({status,row:current,rows},{status:400,row,rows:[]});
    });
  }
  test('storage sentinel PocketBase preserves a neighboring valid millisecond through restore',async()=>{
    const value='0001-01-01T00:00:00.001Z',millis=Date.parse(value);
    assert.equal(domainTask({...wire([]),planned_date:value}).plannedDate,millis);
    // PocketBase uses a space separator; Date.parse treats early years in that
    // non-ISO form as two-digit years. Assert the exact wire bytes before parsing.
    const assertNeighbor=row=>{
      assert.equal(row.planned_date,value.replace('T',' '));
      assert.equal(Date.parse(row.planned_date.replace(' ','T')),millis);
    };
    const row=await seed({planned_date:value});assertNeighbor(row);
    await f.dispose(row,'archive');
    assert.equal((await libraryPayload(row.task_id,'archive')).plannedDate,millis);
    const restored=await create(row.task_id);assertNeighbor(restored);
  });

  test('PocketBase create and omission-safe guarded updates preserve planning and exact unrelated fields',async()=>{
    const row=await seed();assertDate(row,planMillis);
    await patch(row,{title:'כותרת חדשה',client_updated_at:nextVersion});
    const current=await get(row);assertDate(current,planMillis);
    for(const key of ['rich_content','description','time_entries','tags','subtasks','dependencies','due_date'])
      assert.deepEqual(current[key],row[key],key);
    assert.equal(current.title,'כותרת חדשה');
  });
  test('PocketBase guarded null and empty clears are explicit and a later value can be set',async()=>{
    for(const clear of [null,'']){
      const row=await seed();await patch(row,{planned_date:clear,client_updated_at:nextVersion});
      const cleared=await get(row);assertDate(cleared,null);
      await patch(cleared,{planned_date:plan,client_updated_at:newerVersion});assertDate(await get(row),planMillis);
    }
  });
  test('PocketBase invalid date and type refuse atomically in create and guarded update',async()=>{
    for(const invalid of ['not-a-date','+010000-01-01T00:00:00.000Z',123,true,{}]){
      const row=await seed();
      await patch(row,{title:'must-not-commit',planned_date:invalid,client_updated_at:nextVersion},row.client_updated_at,400);
      assert.deepEqual(await get(row),row);
      await f.request('POST','/api/collections/tasks/records',400,
        {...wire([]),owner:f.owner.id,task_id:'invalid-planning-'+(++serial),planned_date:invalid},f.owner);
    }
  });
  test('PocketBase stale and foreign writes preserve the original planning row',async()=>{
    const row=await seed();
    await patch(row,{planned_date:'',client_updated_at:nextVersion},'2026-12-04T12:04:00.000Z',412);
    await patch(row,{planned_date:'',client_updated_at:nextVersion},row.client_updated_at,404,f.foreign);
    assert.deepEqual(await get(row),row);
  });
  for(const kind of ['archive','trash']){
    test('PocketBase '+kind+' disposition preserves date, clear and authored content',async()=>{
      for(const value of [plan,'']){
        const row=await seed({planned_date:value});
        const result=await f.archived(row,kind);
        assert.equal(has(result,'plannedDate'),true);
        assert.equal(result.plannedDate,value?planMillis:null);
        assert.equal(result.richContent,rich);
        assert.equal(result.timeEntries[0].notes,notes);
      }
    });
    test('PocketBase '+kind+' legacy payload retains live planning before deletion',async()=>{
      for(const value of [plan,'']){
        const row=await seed({planned_date:value});
        const payload=payloadFor(row.task_id,{title:'legacy move',richContent:rich});
        assert.equal(has(payload,'plannedDate'),false);
        await put(row.task_id,kind,payload);
        await f.request('GET','/api/collections/tasks/records/'+row.id,404,undefined,f.owner);
        const stored=await libraryPayload(row.task_id,kind);
        assert.equal(has(stored,'plannedDate'),true);assert.equal(stored.plannedDate,value?planMillis:null);
        assert.deepEqual(withoutPlan(stored),payload);
      }
    });
    test('PocketBase '+kind+' prior represented payload survives an unread same-kind update',async()=>{
      for(const value of [planMillis,null]){
        const id='prior-'+kind+'-'+(++serial),prior=payloadFor(id,{plannedDate:value});
        await put(id,kind,prior);
        const edited=withoutPlan({...prior,title:'changed title'});
        await put(id,kind,edited,nextVersion,newerVersion);
        const actual=await libraryPayload(id,kind);assert.equal(has(actual,'plannedDate'),true);
        assert.equal(actual.plannedDate,value);assert.deepEqual(withoutPlan(actual),edited);
      }
    });
  }
  test('PocketBase library move uses live then destination then other placement, with clear stopping fallback',async()=>{
    for(const live of [false,true]){
      const id='precedence-'+(++serial);
      await put(id,'archive',payloadFor(id,{plannedDate:planMillis}));
      if(live)await create(id,{planned_date:''});
      await put(id,'trash',payloadFor(id), '',newerVersion);
      const first=await libraryPayload(id,'trash');assert.equal(first.plannedDate,live?null:planMillis);
      if(!live){
        await put(id,'trash',payloadFor(id,{plannedDate:null}),newerVersion,'2026-12-04T12:40:00.000Z');
        await put(id,'trash',payloadFor(id),'2026-12-04T12:40:00.000Z','2026-12-04T12:50:00.000Z');
        assert.equal((await libraryPayload(id,'trash')).plannedDate,null);
      }
    }
  });
  test('PocketBase explicit library planning wins; invalid values and stale CAS roll back live deletion',async()=>{
    const row=await seed(),id=row.task_id;
    const cleared=payloadFor(id,{plannedDate:null});await put(id,'archive',cleared);
    assert.equal((await libraryPayload(id,'archive')).plannedDate,null);
    const live=await create(id,{planned_date:plan});
    await put(id,'archive',payloadFor(id),'wrong-version',newerVersion,412);
    assert.deepEqual(await get(live),live);
    for(const invalid of ['2026-12-05T08:45:30.125Z',true,{},1e300]){
      await put(id,'archive',payloadFor(id,{plannedDate:invalid}),nextVersion,newerVersion,400);
      assert.deepEqual(await get(live),live);
      assert.equal((await libraryPayload(id,'archive')).plannedDate,null);
    }
    await put(id,'archive',payloadFor(id,{plannedDate:planMillis}),nextVersion,newerVersion);
    assert.equal((await libraryPayload(id,'archive')).plannedDate,planMillis);
  });
  test('PocketBase ordinary unread payload remains unread with no known source and view payloads are untouched',async()=>{
    const id='unread-'+(++serial),payload=payloadFor(id);
    await put(id,'trash',payload);assert.deepEqual(await libraryPayload(id,'trash'),payload);
    const view={id:'view-'+(++serial),plannedDate:'not a task field',title:'view'};
    await put(view.id,'view',view);assert.deepEqual(await libraryPayload(view.id,'view'),view);
  });
  test('PocketBase legacy create restores planning from live recovery records; explicit input wins',async()=>{
    for(const kind of ['archive','trash'])for(const value of [planMillis,null]){
      const id='restore-'+kind+'-'+(++serial);
      await put(id,kind,payloadFor(id,{plannedDate:value}));
      const restored=await create(id);assertDate(restored,value);
      const override='override-'+(++serial);
      await put(override,kind,payloadFor(override,{plannedDate:planMillis}));
      assertDate(await create(override,{planned_date:''}),null);
    }
  });
  test('PocketBase legacy create ignores deleted and foreign recovery payloads',async()=>{
    const id='deleted-'+(++serial),payload=payloadFor(id,{plannedDate:planMillis});
    await put(id,'trash',payload);await put(id,'trash',payload,nextVersion,newerVersion,204,true);
    assertDate(await create(id),null);
    const foreign='foreign-'+(++serial);
    await put(foreign,'archive',payloadFor(foreign,{plannedDate:planMillis}));
    const other=await create(foreign,{},f.foreign);assertDate(other,null);
  });
  test('PocketBase original dataset generation refusal prevents old-client restore and preserves recovery',async()=>{
    const id='generation-'+(++serial);await put(id,'trash',payloadFor(id,{plannedDate:planMillis}));
    const generation=await f.request('GET','/api/gsd/dataset',200,undefined,f.owner);
    const invalid='old-generation-0000000000000000';
    await f.request('POST','/api/collections/tasks/records',409,
      {...wire([]),owner:f.owner.id,task_id:id},f.owner,{'X-GSD-Dataset-Generation':invalid});
    assert.equal((await libraryPayload(id,'trash')).plannedDate,planMillis);
    const restored=await create(id,{},f.owner,{'X-GSD-Dataset-Generation':generation.generation});
    assertDate(restored,planMillis);
  });
  test('PocketBase invalid recurrence successor rolls back completion and valid successor retains planning',async()=>{
    const row=await seed({completed:false,recurrence:'monthly',planned_date:'2026-01-31T08:45:30.125Z'});
    const next=nextRecurringTask(row,nextVersion,()=> 'recurrence-'+(++serial));
    const body={expected_version:row.client_updated_at,data:{completed:true,client_updated_at:nextVersion},spawn_next:{...next,planned_date:'bad-date'}};
    await f.request('PATCH','/api/gsd/tasks/'+row.id,400,body,f.owner);assert.deepEqual(await get(row),row);
    body.spawn_next=next;await f.request('PATCH','/api/gsd/tasks/'+row.id,204,body,f.owner);
    const q=new URLSearchParams({filter:'task_id = "'+next.task_id+'"'});
    const page=await f.request('GET','/api/collections/tasks/records?'+q,200,undefined,f.owner);
    assert.equal(page.items.length,1);assertDate(page.items[0],Date.parse('2026-02-28T08:45:30.125Z'));
  });
}

if(mode==='mcp'){
  const issuer='https://cloud.example/gsd-cloud';
  const mcpPlan='2026-12-06T10:15:30.125+02:00';
  const mcpISO='2026-12-06T08:15:30.125Z';
  let f,app,origin,writer,reader,foreign,callSerial=0;
  const resultValue=result=>{
    assert.equal(result?.isError,false,JSON.stringify(result));
    return JSON.parse(result.content[0].text);
  };
  const request=async(route,body,token,form=false)=>{
    const response=await fetch(origin+route,{
      method:body===undefined?'GET':'POST',redirect:'manual',
      headers:{'content-type':form?'application/x-www-form-urlencoded':'application/json',
        ...(token?{authorization:'Bearer '+token}:{})},
      body:body===undefined?undefined:form?new URLSearchParams(body):JSON.stringify(body),
      signal:AbortSignal.timeout(14000)
    });
    const raw=await response.text();let value;try{value=JSON.parse(raw);}catch{value=raw;}
    return {status:response.status,headers:response.headers,value};
  };
  const grant=async(label='owner',scope='gsd.read gsd.write offline_access')=>{
    const redirect='https://chatgpt.com/connector_platform_oauth_redirect';
    const registered=await request('/oauth/register',{redirect_uris:[redirect]});
    assert.equal(registered.status,201);
    const client=registered.value.client_id,verifier=randomBytes(36).toString('base64url');
    const page=await request('/oauth/authorize?'+new URLSearchParams({
      client_id:client,redirect_uri:redirect,response_type:'code',
      code_challenge:createHash('sha256').update(verifier).digest('base64url'),
      code_challenge_method:'S256',scope,resource:issuer+'/mcp'
    }));
    assert.equal(page.status,200);
    const pending=page.value.match(/name="request" value="([^"]+)"/);
    assert.ok(pending,'Original consent form is required');
    const login=await request('/oauth/login',{request:pending[1],
      email:'library-timer-'+label+'@example.invalid',
      password:'Synthetic-library-timer-'+label+'-Password1!'},null,true);
    assert.equal(login.status,302);
    const code=new URL(login.headers.get('location')).searchParams.get('code');
    const exchanged=await request('/oauth/token',{grant_type:'authorization_code',
      client_id:client,redirect_uri:redirect,code,code_verifier:verifier,resource:issuer+'/mcp'},null,true);
    assert.equal(exchanged.status,200);
    return exchanged.value.access_token;
  };
  const rpc=async(token,method,params={})=>{
    const response=await request('/mcp',{jsonrpc:'2.0',id:++callSerial,method,params},token);
    assert.equal(response.status,200);
    assert.equal(response.value.error,undefined,JSON.stringify(response.value));
    return response.value.result;
  };
  const call=(name,args,token=writer)=>rpc(token,'tools/call',{name,arguments:args});
  const create=async(extra={})=>resultValue(await call('create_task',{title:'MCP canonical plan',...extra}));
  const read=async(id)=>resultValue(await call('get_task',{id})).task;
  const allRows=()=>f.request('GET','/api/collections/tasks/records?perPage=500',200,undefined,f.owner);
  const assertPlan=(row,iso=mcpISO)=>{
    assert.equal(typeof row.planned_date,'string');
    assert.equal(row.planned_date.replace(' ','T'),iso);
  };
  before(async()=>{
    f=pocketbaseFixture();
    try{
      await f.start();
      const stateDir=join(resolve(process.env.GSD_PLANNED_EVIDENCE_DIR),'gateway');
      mkdirSync(stateDir,{mode:0o700});
      app=createGateway({publicOrigin:issuer,pbOrigin:f.origin,stateDir});
      await new Promise((resolve,reject)=>{
        app.server.once('error',reject);app.server.listen(0,'127.0.0.1',resolve);
      });
      origin='http://127.0.0.1:'+app.server.address().port;
      writer=await grant();reader=await grant('owner','gsd.read');foreign=await grant('foreign');
    }catch(error){
      if(app?.server.listening){app.server.closeAllConnections();await new Promise(r=>app.server.close(r));}
      await f.close();throw error;
    }
  });
  after(async()=>{
    try{
      if(app?.server.listening){app.server.closeAllConnections();await new Promise(r=>app.server.close(r));}
      assert.equal(Boolean(app?.server.listening),false);
    }finally{if(f)await f.close();}
  });
  test('MCP planning discovery exposes distinct canonical create update and clear arguments',async()=>{
    const list=await rpc(writer,'tools/list');
    for(const name of ['create_task','update_task']){
      const spec=list.tools.find(t=>t.name===name);assert.ok(spec);
      assert.equal(spec.inputSchema.properties.planned_at.type,'string');
      assert.equal(spec.inputSchema.properties.due_at.type,'string');
      assert.ok(spec.inputSchema.required.includes(name==='create_task'?'title':'id'));
      assert.equal(spec.inputSchema.additionalProperties,false);
    }
    assert.equal(list.tools.find(t=>t.name==='update_task').inputSchema.properties.clear_planned.type,'boolean');
  });
  test('MCP planning create preserves original ID rich content and independent due date',async()=>{
    const created=await create({planned_at:mcpPlan,due_at:'2026-12-08T17:00:00Z',
      rich_source:'# Plan\nKeep authored Hebrew שלום',rich_plain_text:'Keep authored Hebrew שלום'});
    const row=await read(created.taskId);
    assert.equal(row.id,created.recordId);assert.equal(row.task_id,created.taskId);assertPlan(row);
    assert.equal(row.due_date.replace(' ','T'),'2026-12-08T17:00:00.000Z');
    assert.equal(JSON.parse(row.rich_content).source,'# Plan\nKeep authored Hebrew שלום');
    const list=resultValue(await call('list_tasks',{}));
    const found=list.tasks.find(t=>t.task_id===created.taskId);assert.ok(found);assertPlan(found);
    assert.equal(found.has_rich_content,true);assert.equal(found.rich_content,undefined);
  });
  test('MCP planning edit and unrelated updates retain canonical data and exact rich document',async()=>{
    const created=await create({planned_at:mcpPlan,due_at:'2026-12-08T17:00:00Z',
      rich_source:'Original notes',rich_plain_text:'Original notes',tags:['שלום','retained']});
    const original=await read(created.taskId);
    resultValue(await call('update_task',{id:created.taskId,planned_at:'2026-12-07T11:30:00.250Z'}));
    const edited=await read(created.taskId);
    assert.equal(edited.id,original.id);assert.equal(edited.task_id,original.task_id);
    assertPlan(edited,'2026-12-07T11:30:00.250Z');
    for(const key of ['rich_content','description','due_date','tags','dependencies','time_entries'])
      assert.deepEqual(edited[key],original[key]);
    resultValue(await call('update_task',{id:created.taskId,title:'A separate edit',clear_planned:false}));
    const renamed=await read(created.taskId);assertPlan(renamed,'2026-12-07T11:30:00.250Z');
    assert.equal(renamed.rich_content,original.rich_content);
  });
  test('MCP planning explicit clear is separate from omission and clearing the deadline',async()=>{
    const created=await create({planned_at:mcpPlan,due_at:'2026-12-08T17:00:00Z'});
    resultValue(await call('update_task',{id:created.taskId,clear_due:true}));
    assertPlan(await read(created.taskId));assert.equal((await read(created.taskId)).due_date,'');
    resultValue(await call('update_task',{id:created.taskId,clear_planned:true}));
    assert.equal((await read(created.taskId)).planned_date,'');
    resultValue(await call('update_task',{id:created.taskId,title:'Still intentionally unplanned'}));
    assert.equal((await read(created.taskId)).planned_date,'');
    assert.equal((await read((await create()).taskId)).planned_date,'');
  });
  test('MCP planning rejects impossible ambiguous unrepresentable and mistyped values without task writes',async()=>{
    const created=await create({planned_at:mcpPlan,rich_source:'Keep',rich_plain_text:'Keep'});
    const invalid=[
      '2026-02-30T12:00:00Z','2026-12-06T24:00:00Z','2026-12-06T12:00:00',
      '0001-01-01T00:00:00.000Z','0001-01-01T02:00:00.000+02:00',
      '+010000-01-01T00:00:00Z','bad-date','',null,42
    ];
    for(const [i,planned_at] of invalid.entries()){
      const before=await allRows();
      assert.equal((await call('create_task',{title:'Must not create',planned_at,request_id:'invalid-plan-create-'+i})).isError,true);
      assert.equal((await call('update_task',{id:created.taskId,title:'Must not commit',planned_at,request_id:'invalid-plan-update-'+i})).isError,true);
      assert.deepEqual(await allRows(),before,'Invalid planning cannot commit any task field');
    }
    const before=await allRows();
    assert.equal((await call('update_task',{id:created.taskId,planned_at:mcpPlan,clear_planned:true})).isError,true);
    assert.deepEqual(await allRows(),before,'Conflicting set and clear must not silently lose data');
  });
  test('MCP planning neighboring representable instant survives the original DateField',async()=>{
    const created=await create({planned_at:'0001-01-01T00:00:00.001Z'});
    assertPlan(await read(created.taskId),'0001-01-01T00:00:00.001Z');
  });
  test('MCP planning request replay cannot create or apply a second mutation',async()=>{
    const args={title:'Idempotent plan',planned_at:mcpPlan,request_id:'planning-create-replay'};
    const first=await call('create_task',args),before=await allRows();
    assert.deepEqual(await call('create_task',args),first);assert.deepEqual(await allRows(),before);
    const id=resultValue(first).taskId;
    const update={id,planned_at:'2026-12-09T05:00:00.375Z',request_id:'planning-update-replay'};
    const changed=await call('update_task',update),after=await allRows();
    resultValue(changed);assert.deepEqual(await call('update_task',update),changed);
    assert.deepEqual(await allRows(),after);assertPlan(await read(id),'2026-12-09T05:00:00.375Z');
  });
  test('MCP planning respects read-only scope and account isolation',async()=>{
    const created=await create({planned_at:mcpPlan}),before=await allRows();
    assert.equal((await call('update_task',{id:created.taskId,clear_planned:true},reader)).isError,true);
    assert.equal((await call('update_task',{id:created.taskId,planned_at:mcpPlan},foreign)).isError,true);
    assert.deepEqual(await allRows(),before);
  });
  test('MCP planning trash carries the same canonical task and numeric recovery timestamp',async()=>{
    const created=await create({planned_at:mcpPlan,rich_source:'Retained document',rich_plain_text:'Retained document'});
    const original=await read(created.taskId);
    resultValue(await call('delete_task',{id:created.taskId}));
    const records=await f.library(created.taskId,'trash');assert.equal(records.length,1);
    const payload=JSON.parse(records[0].payload);
    assert.equal(payload.id,created.taskId);assert.equal(payload.plannedDate,Date.parse(mcpISO));
    assert.equal(payload.richContent,original.rich_content);
    assert.equal(payload.description,original.description);
  });
}
