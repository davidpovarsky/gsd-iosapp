import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {createHash,randomBytes} from 'node:crypto';
import {createGateway} from './server.mjs';

// Public HTTP uses the original gateway and OAuth flow. Only PocketBase storage
// is synthetic, following request-receipts.test.mjs; no production account runs.
const issuer='https://cloud.example/gsd-cloud';
const value=result=>{
  assert.equal(result?.isError,false,JSON.stringify(result));
  return JSON.parse(result.content[0].text);
};
const bytesEqual=(actual,expected)=>{
  assert.equal(typeof actual,'string');
  assert.deepEqual(Buffer.from(actual,'utf8'),Buffer.from(expected,'utf8'));
};
const listen=server=>new Promise((resolve,reject)=>{
  server.once('error',reject);
  server.listen(0,'127.0.0.1',()=>{server.off('error',reject);resolve();});
});
const close=async server=>{
  if(!server?.listening)return;
  server.closeAllConnections();
  await new Promise((resolve,reject)=>server.close(error=>error?reject(error):resolve()));
};

async function fixture(t) {
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-collection-limits-'));
  let app,pb,writes=0,pbCalls=0,serial=0,patchAttempts=0,readGate=null;
  const rows=new Map(),tokens=new Map(),fixtureErrors=[];
  t.after(async()=>{
    if(readGate) {
      clearTimeout(readGate.timer);
      for(const pending of readGate.pending)pending.reply(503,{message:'Fixture closing'});
      readGate=null;
    }
    try {await close(app?.server);}
    finally {try {await close(pb);} finally {await fs.rm(stateDir,{recursive:true,force:true});}}
    assert.deepEqual(fixtureErrors,[],'Synthetic storage must not hide a fixture error');
    assert.equal(Boolean(app?.server.listening),false);
    assert.equal(Boolean(pb?.listening),false);
  });
  pb=http.createServer(async(req,res)=>{
    const reply=(status,body)=>{
      res.writeHead(status,{'content-type':'application/json'});res.end(JSON.stringify(body));
    };
    try {
      const chunks=[];for await(const chunk of req)chunks.push(chunk);
      const raw=Buffer.concat(chunks).toString('utf8'),body=raw?JSON.parse(raw):{};
      if(req.url.endsWith('/auth-with-password')) {
        const id=body.identity.startsWith('second')?'account22222222':'account11111111';
        const token='h.'+Buffer.from(JSON.stringify({id,exp:9999999999})).toString('base64url')+'.s';
        tokens.set(token,id);return reply(200,{token,record:{id}});
      }
      const owner=tokens.get(req.headers.authorization);
      if(!owner)return reply(401,{message:'Authentication required'});
      pbCalls++;
      if(req.url.startsWith('/api/collections/tasks/records')&&req.method==='GET') {
        const payload={items:structuredClone([...rows.values()].filter(row=>row.owner===owner)),totalPages:1};
        if(readGate&&readGate.owner===owner) {
          const gate=readGate;
          gate.observation.snapshots.push({phase:gate.phase,items:structuredClone(payload.items)});
          gate.pending.push({reply,payload});
          if(gate.pending.length===2) {
            const pending=gate.pending.splice(0);gate.phase++;
            if(gate.phase===2){clearTimeout(gate.timer);readGate=null;gate.observation.finished=true;}
            for(const response of pending)response.reply(200,response.payload);
          }
          return;
        }
        return reply(200,payload);
      }
      if(req.url==='/api/collections/tasks/records'&&req.method==='POST') {
        assert.equal(body.owner,owner);
        const row={...body,id:'record'+String(++serial).padStart(10,'0')};
        rows.set(row.id,row);writes++;return reply(200,row);
      }
      if(req.url.startsWith('/api/gsd/tasks/')&&req.method==='PATCH') {
        patchAttempts++;
        const id=req.url.split('/').at(-1),row=rows.get(id);
        if(!row||row.owner!==owner)return reply(404,{message:'Not found'});
        if(row.client_updated_at!==body.expected_version)return reply(412,{message:'Conflict'});
        Object.assign(row,body.data);writes++;return reply(200,row);
      }
      fixtureErrors.push(req.method+' '+req.url);
      return reply(404,{message:'Unexpected synthetic storage endpoint'});
    } catch(error) {
      fixtureErrors.push(error.message);
      return reply(500,{message:'Synthetic storage fixture failed'});
    }
  });
  await listen(pb);
  app=createGateway({publicOrigin:issuer,pbOrigin:'http://127.0.0.1:'+pb.address().port,stateDir});
  await listen(app.server);
  const origin='http://127.0.0.1:'+app.server.address().port;
  const request=async(route,body,token,form=false)=>{
    const response=await fetch(origin+route,{method:body===undefined?'GET':'POST',redirect:'manual',
      headers:{'content-type':form?'application/x-www-form-urlencoded':'application/json',
        ...(token?{authorization:'Bearer '+token}:{})},
      body:body===undefined?undefined:form?new URLSearchParams(body):JSON.stringify(body)});
    const raw=await response.text();let result;try {result=JSON.parse(raw);}catch {result=raw;}
    return {status:response.status,headers:response.headers,value:result};
  };
  const grant=async(identity='first@example.invalid')=>{
    const redirect='https://chatgpt.com/connector_platform_oauth_redirect';
    const registered=await request('/oauth/register',{redirect_uris:[redirect]});
    assert.equal(registered.status,201);
    const client=registered.value.client_id,verifier=randomBytes(36).toString('base64url');
    const page=await request('/oauth/authorize?'+new URLSearchParams({client_id:client,redirect_uri:redirect,
      response_type:'code',code_challenge:createHash('sha256').update(verifier).digest('base64url'),
      code_challenge_method:'S256',scope:'gsd.read gsd.write offline_access',resource:issuer+'/mcp'}));
    assert.equal(page.status,200);
    const pending=page.value.match(/name="request" value="([^"]+)"/);
    assert.ok(pending,'Original consent page must expose its ordinary form request');
    const login=await request('/oauth/login',{request:pending[1],email:identity,password:'fixture-password'},null,true);
    assert.equal(login.status,302);
    const code=new URL(login.headers.get('location')).searchParams.get('code');
    const exchanged=await request('/oauth/token',{grant_type:'authorization_code',client_id:client,
      redirect_uri:redirect,code,code_verifier:verifier,resource:issuer+'/mcp'},null,true);
    assert.equal(exchanged.status,200);assert.equal(typeof exchanged.value.access_token,'string');
    return exchanged.value.access_token;
  };
  const rpc=async(token,method,params={})=>{
    const result=await request('/mcp',{jsonrpc:'2.0',id:1,method,params},token);
    assert.equal(result.status,200);assert.equal(result.value.jsonrpc,'2.0');
    assert.equal(result.value.error,undefined);
    return result.value.result;
  };
  const call=(token,name,args)=>rpc(token,'tools/call',{name,arguments:args});
  const row=id=>[...rows.values()].find(record=>record.task_id===id);
  const seed=async(token,args={})=>{
    const created=value(await call(token,'create_task',{title:'Existing task',...args}));
    return row(created.taskId);
  };
  const snapshot=async()=>({
    rows:structuredClone([...rows.values()]),writes,patchAttempts,pbCalls,
    state:JSON.parse(await fs.readFile(path.join(stateDir,'gateway-state.json'),'utf8'))
  });
  const seedStoredClone=(template,id,changes={})=>{
    const row={...structuredClone(template),id:'record'+String(++serial).padStart(10,'0'),
      task_id:id,title:'Dependency '+id,subtasks:[],dependencies:[],...changes};
    rows.set(row.id,row);return row;
  };
  const armConcurrentReads=owner=>{
    assert.equal(readGate,null);
    const observation={snapshots:[],finished:false};
    const gate={owner,phase:0,pending:[],observation,timer:null};
    // Two original executeTool list reads, then two original getRow reads.
    // Responses contain the actual snapshot captured before either PATCH.
    gate.timer=setTimeout(()=>{
      fixtureErrors.push('Synthetic two-phase read barrier did not complete');
      for(const pending of gate.pending)pending.reply(500,{message:'Synthetic barrier deadline'});
      if(readGate===gate)readGate=null;
    },5000);
    readGate=gate;return observation;
  };
  return {grant,call,rpc,seed,row,rows,snapshot,seedStoredClone,armConcurrentReads,
    writes:()=>writes,pbCalls:()=>pbCalls,patchAttempts:()=>patchAttempts};
}


const subtaskMessage='A task can have at most 50 subtasks.';
const dependencyMessage='A task can depend on at most 50 tasks.';
const children=count=>Array.from({length:count},(_,i)=>({
  id:'child-'+String(i).padStart(3,'0'),title:'ילד e\u0301 '+i,completed:i%3===0
}));
const dependencyIDs=Array.from({length:54},(_,i)=>'dependency-'+String(i).padStart(3,'0'));
async function prepared(f,token,{subtasks=0,dependencies=0}={}) {
  const row=await f.seed(token,{title:'Current task e\u0301',
    description:'שימור e\u0301 Current',tags:['retained'],rich_source:'**שימור e\u0301**\n\nCurrent',
    rich_plain_text:'שימור e\u0301 Current'});
  row.subtasks=children(subtasks);
  row.dependencies=dependencyIDs.slice(0,dependencies);
  row.focus_date='2026-06-15';row.focus_rank=7;
  row.time_entries=[{id:'timer-existing',startedAt:'2026-06-01T10:00:00.000Z',
    endedAt:'2026-06-01T10:02:00.000Z',minutes:2,notes:'Keep notes'}];
  for(const id of dependencyIDs)f.seedStoredClone(row,id);
  return row;
}
const receiptKey=(owner,id)=>createHash('sha256').update(JSON.stringify([owner,id])).digest('hex');
async function capRefused(f,token,row,tool,args,message) {
  assert.equal(typeof args.request_id,'string');
  const before=await f.snapshot();
  const result=await f.call(token,tool,args);
  assert.equal(result.isError,true,'Original count limit must refuse this addition');
  assert.equal(result.content[0].text,message);
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows,'The full current row and all account rows must survive refusal');
  assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts,'Cap refusal must precede PATCH');
  assert.ok(after.pbCalls>before.pbCalls,'The current account row must actually be read');
  const key=receiptKey(row.owner,args.request_id);
  assert.equal(after.state.receipts[key].status,'failed');
  assert.ok(after.state.receipts[key].result,'Definitive failure must retain the original sealed receipt');
  assert.equal(Object.keys(after.state.receipts).length,Object.keys(before.state.receipts).length+1);
  assert.equal(Object.keys(after.state.audit).length,Object.keys(before.state.audit).length+2,
    'Original intent and failed audit remain; this is not a zero-ledger-write claim');
  assert.deepEqual(await f.call(token,tool,args),result);
  const replay=await f.snapshot();
  assert.deepEqual(replay.rows,after.rows);
  assert.equal(replay.pbCalls,after.pbCalls);
  assert.equal(replay.patchAttempts,after.patchAttempts);
  assert.equal(replay.writes,after.writes);
  assert.deepEqual(replay.state.receipts,after.state.receipts);
  assert.deepEqual(replay.state.audit,after.state.audit);
  return {result,key,after};
}
for(const count of [50,51])test('Current subtask count '+count+' refuses another child before storage and replays definite failure',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{subtasks:count});
  const foreignToken=await f.grant('second@example.invalid');
  await f.seed(foreignToken,{title:'Foreign preserved',rich_source:'**Foreign**',rich_plain_text:'Foreign'});
  await capRefused(f,token,row,'add_subtask',{id:row.task_id,title:'New child',request_id:'subtask-cap-'+count},subtaskMessage);
});
for(const count of [50,51])test('Current distinct dependency count '+count+' refuses another edge without truncation',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{dependencies:count});
  await capRefused(f,token,row,'add_dependency',{id:row.task_id,dependency_id:dependencyIDs[53],
    request_id:'dependency-cap-'+count},dependencyMessage);
});
test('Subtask 49 to 50 keeps existing child identities, unrelated fields and completed receipt',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{subtasks:49});
  const original=structuredClone(row),before=await f.snapshot();
  const args={id:row.task_id,title:'חדש 🙂 e\u0301',request_id:'last-child'};
  const result=await f.call(token,'add_subtask',args);value(result);
  assert.equal(row.subtasks.length,50);
  assert.deepEqual(row.subtasks.slice(0,49),original.subtasks);
  assert.equal(row.subtasks[49].title,args.title);
  assert.equal(row.subtasks[49].completed,false);
  assert.ok(!original.subtasks.some(child=>child.id===row.subtasks[49].id));
  const expected={...original,subtasks:row.subtasks,client_updated_at:row.client_updated_at,device_id:row.device_id};
  assert.deepEqual(row,expected);bytesEqual(row.rich_content,original.rich_content);
  assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
  const after=await f.snapshot();assert.equal(after.state.receipts[receiptKey(row.owner,args.request_id)].status,'completed');
  assert.deepEqual(await f.call(token,'add_subtask',args),result);
  assert.equal(f.writes(),after.writes);assert.equal(f.pbCalls(),after.pbCalls);
});
test('Dependency 49 to 50 preserves existing order, unrelated fields and completed receipt',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{dependencies:49});
  const original=structuredClone(row),before=await f.snapshot();
  const args={id:row.task_id,dependency_id:dependencyIDs[53],request_id:'last-edge'};
  const result=await f.call(token,'add_dependency',args);value(result);
  assert.deepEqual(row.dependencies,[...original.dependencies,dependencyIDs[53]]);
  assert.deepEqual(row,{...original,dependencies:row.dependencies,client_updated_at:row.client_updated_at,device_id:row.device_id});
  bytesEqual(row.rich_content,original.rich_content);
  assert.equal(f.writes(),before.writes+1);
  const after=await f.snapshot();assert.equal(after.state.receipts[receiptKey(row.owner,args.request_id)].status,'completed');
  assert.deepEqual(await f.call(token,'add_dependency',args),result);
  assert.equal(f.writes(),after.writes);assert.equal(f.pbCalls(),after.pbCalls);
});
test('Duplicate dependency retains the original write behavior at and above the cap',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  for(const count of [50,51]) {
    row.dependencies=dependencyIDs.slice(0,count);
    const before=structuredClone(row),writes=f.writes();
    value(await f.call(token,'add_dependency',{id:row.task_id,dependency_id:dependencyIDs[0],
      request_id:'duplicate-'+count}));
    assert.deepEqual(row.dependencies,before.dependencies);
    assert.ok(Date.parse(row.client_updated_at)>Date.parse(before.client_updated_at));
    assert.deepEqual(row,{...before,client_updated_at:row.client_updated_at,device_id:row.device_id});
    assert.equal(f.writes(),writes+1);
  }
});
test('Existing Set normalization accepts a legacy duplicated array with only 49 distinct dependencies',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{dependencies:49});
  const original=[...row.dependencies];
  row.dependencies.push(original[0],original[1],original[0]);
  assert.equal(row.dependencies.length,52);
  value(await f.call(token,'add_dependency',{id:row.task_id,dependency_id:dependencyIDs[53]}));
  assert.deepEqual(row.dependencies,[...original,dependencyIDs[53]]);
  assert.equal(row.dependencies.length,50);
});
test('Original missing endpoint, self and indirect cycle errors precede the full-count guard',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{dependencies:50});
  f.row(dependencyIDs[53]).dependencies=[row.task_id];
  for(const [dependency,message] of [
    ['missing-dependency','Dependency not found in this account'],
    [row.task_id,'Dependency would create a cycle'],
    [dependencyIDs[53],'Dependency would create a cycle']
  ]) {
    const before=await f.snapshot();
    const result=await f.call(token,'add_dependency',{id:row.task_id,dependency_id:dependency});
    assert.equal(result.isError,true);assert.equal(result.content[0].text,message);
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
test('Dependency removal at the cap stays supported and leaves rich content intact',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,{dependencies:50});
  const original=structuredClone(row),writes=f.writes();
  value(await f.call(token,'remove_dependency',{id:row.task_id,dependency_id:dependencyIDs[10]}));
  assert.deepEqual(row.dependencies,original.dependencies.filter(x=>x!==dependencyIDs[10]));
  bytesEqual(row.rich_content,original.rich_content);
  assert.equal(f.writes(),writes+1);
});
test('Missing or foreign target rows remain inaccessible before either count guard',async t=>{
  const f=await fixture(t),a=await f.grant(),b=await f.grant('second@example.invalid');
  const own=await prepared(f,a),foreign=await f.seed(b,{title:'Private'});
  foreign.subtasks=children(50);foreign.dependencies=dependencyIDs.slice(0,50);
  for(const id of ['missing-task-id',foreign.task_id])for(const [tool,args] of [
    ['add_subtask',{id,title:'Valid'}],
    ['add_dependency',{id,dependency_id:own.task_id}]
  ]) {
    const before=await f.snapshot(),result=await f.call(a,tool,args);
    assert.equal(result.isError,true);assert.equal(result.content[0].text,'Task not found in this account');
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
for(const kind of ['subtask','dependency'])test('Two concurrent '+kind+' additions at 49 retain the original single-winner CAS boundary',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await prepared(f,token,kind==='subtask'?{subtasks:49}:{dependencies:49});
  const original=structuredClone(row),before=await f.snapshot(),gate=f.armConcurrentReads(row.owner);
  const tool=kind==='subtask'?'add_subtask':'add_dependency';
  const args=[0,1].map(i=>kind==='subtask'?
    {id:row.task_id,title:'Concurrent '+i,request_id:kind+'-race-'+i}:
    {id:row.task_id,dependency_id:dependencyIDs[52+i],request_id:kind+'-race-'+i});
  const results=await Promise.all(args.map(input=>f.call(token,tool,input)));
  assert.equal(gate.finished,true);
  assert.deepEqual(gate.snapshots.map(x=>x.phase),[0,0,1,1]);
  const field=kind==='subtask'?'subtasks':'dependencies';
  assert.deepEqual(gate.snapshots.map(x=>x.items.find(x=>x.task_id===row.task_id)[field].length),[49,49,49,49]);
  const accepted=results.map((x,i)=>({x,i})).filter(({x})=>x.isError===false);
  const rejected=results.filter(x=>x.isError===true);
  assert.equal(accepted.length,1);assert.equal(rejected.length,1);
  assert.equal(rejected[0].content[0].text,'Conflict');
  assert.equal(row[field].length,50);
  assert.deepEqual(row[field].slice(0,49),original[field]);
  const winning=accepted[0].i;
  if(kind==='subtask')assert.equal(row.subtasks[49].title,args[winning].title);
  else assert.equal(row.dependencies[49],args[winning].dependency_id);
  assert.deepEqual(row,{...original,[field]:row[field],client_updated_at:row.client_updated_at,device_id:row.device_id});
  bytesEqual(row.rich_content,original.rich_content);
  const after=await f.snapshot();
  assert.equal(after.writes,before.writes+1);
  assert.equal(after.patchAttempts,before.patchAttempts+2);
  assert.deepEqual(args.map(x=>after.state.receipts[receiptKey(row.owner,x.request_id)].status).sort(),['completed','failed']);
  const calls=f.pbCalls();
  for(let i=0;i<2;i++)assert.deepEqual(await f.call(token,tool,args[i]),results[i]);
  assert.equal(f.pbCalls(),calls);assert.equal(f.writes(),after.writes);
});
for(const kind of ['subtask','dependency'])test('A definitive '+kind+' cap receipt survives a later count change; a new request can proceed',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await prepared(f,token,kind==='subtask'?{subtasks:50}:{dependencies:50});
  const tool=kind==='subtask'?'add_subtask':'add_dependency';
  const args=kind==='subtask'?{id:row.task_id,title:'After removal',request_id:'old-cap'}:
    {id:row.task_id,dependency_id:dependencyIDs[53],request_id:'old-cap'};
  const {result}=await capRefused(f,token,row,tool,args,kind==='subtask'?subtaskMessage:dependencyMessage);
  const field=kind==='subtask'?'subtasks':'dependencies';
  row[field].pop(); // A later persisted synthetic-account change, outside the gateway request.
  const before=await f.snapshot();
  assert.deepEqual(await f.call(token,tool,args),result);
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.pbCalls,before.pbCalls);
  assert.equal(after.patchAttempts,before.patchAttempts);
  value(await f.call(token,tool,{...args,request_id:'new-after-cap'}));
  assert.equal(row[field].length,50);
  assert.equal(f.writes(),before.writes+1);
});
test('Original non-array fallback remains supported for each add handler',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  row.subtasks=null;row.dependencies=null;
  value(await f.call(token,'add_subtask',{id:row.task_id,title:'First child'}));
  value(await f.call(token,'add_dependency',{id:row.task_id,dependency_id:dependencyIDs[0]}));
  assert.equal(row.subtasks.length,1);assert.deepEqual(row.dependencies,[dependencyIDs[0]]);
});
