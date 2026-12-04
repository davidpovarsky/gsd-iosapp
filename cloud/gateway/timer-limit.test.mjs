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
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-timer-limit-'));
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
  app=createGateway({publicOrigin:issuer,pbOrigin:'http://127.0.0.1:'+pb.address().port,stateDir,clock:()=>Date.parse(fixedNow)});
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


const capMessage='A task can have at most 1000 time entries.';
const fixedNow='2026-12-04T12:00:00.000Z';
const history=count=>Array.from({length:count},(_,i)=>({
  id:'timer-'+String(i).padStart(4,'0'),
  startedAt:'2026-12-04T11:00:00.000Z',endedAt:'2026-12-04T11:01:00.000Z',
  minutes:1,notes:'מקור e\u0301 '+i
}));
async function prepared(f,token,count=0) {
  const row=await f.seed(token,{title:'Current timer task e\u0301',
    description:'שימור e\u0301 Current',tags:['retained'],
    rich_source:'**שימור e\u0301**\n\nCurrent',rich_plain_text:'שימור e\u0301 Current'});
  row.time_entries=history(count);row.time_spent=37;
  row.focus_date='2026-12-04';row.focus_rank=7;
  row.subtasks=[{id:'existing-child',title:'Child 🙂',completed:true}];
  row.dependencies=['existing-dependency'];
  return row;
}
const receiptKey=(owner,id)=>createHash('sha256').update(JSON.stringify([owner,id])).digest('hex');
async function capRefused(f,token,row,args) {
  const before=await f.snapshot(),result=await f.call(token,'start_timer',args);
  assert.equal(result.isError,true,'Original maximum must refuse another timer entry');
  assert.equal(result.content[0].text,capMessage);
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows,'The entire current row, history and foreign rows survive refusal');
  assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts,'The count guard must precede PATCH');
  assert.ok(after.pbCalls>before.pbCalls,'Original current-row lookup must execute');
  const key=receiptKey(row.owner,args.request_id);
  assert.equal(after.state.receipts[key].status,'failed');
  assert.ok(after.state.receipts[key].result);
  assert.equal(Object.keys(after.state.receipts).length,Object.keys(before.state.receipts).length+1);
  assert.equal(Object.keys(after.state.audit).length,Object.keys(before.state.audit).length+2,
    'Intent and failed audit remain; rejection is not zero ledger writes');
  assert.deepEqual(await f.call(token,'start_timer',args),result);
  const replay=await f.snapshot();
  assert.deepEqual(replay.rows,after.rows);
  assert.equal(replay.pbCalls,after.pbCalls);
  assert.equal(replay.patchAttempts,after.patchAttempts);
  assert.equal(replay.writes,after.writes);
  assert.deepEqual(replay.state.receipts,after.state.receipts);
  assert.deepEqual(replay.state.audit,after.state.audit);
  return {result,after};
}
for(const count of [1000,1001])test('Current timer history '+count+' refuses append before PATCH and replays definite failure',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,count);
  const other=await f.grant('second@example.invalid');
  await f.seed(other,{title:'Private preserved',rich_source:'**Private**',rich_plain_text:'Private'});
  await capRefused(f,token,row,{id:row.task_id,request_id:'timer-cap-'+count});
});
test('Timer 999 to 1000 preserves exact ordered history, unrelated state and successful replay',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,999);
  row.completed=true;row.completed_at='2026-12-03T10:00:00.000Z';
  const original=structuredClone(row),before=await f.snapshot();
  const args={id:row.task_id,request_id:'last-timer'};
  const result=await f.call(token,'start_timer',args);
  assert.deepEqual(value(result),{taskId:row.task_id,started:true});
  assert.equal(row.time_entries.length,1000);
  assert.deepEqual(row.time_entries.slice(0,999),original.time_entries);
  const added=row.time_entries[999];
  assert.equal(typeof added.id,'string');assert.ok(added.id.length>0);
  assert.ok(!original.time_entries.some(entry=>entry.id===added.id));
  assert.deepEqual(added,{id:added.id,startedAt:fixedNow,endedAt:'',minutes:0});
  assert.deepEqual(row,{...original,time_entries:row.time_entries,
    client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  assert.ok(Date.parse(row.client_updated_at)>Date.parse(original.client_updated_at));
  bytesEqual(row.rich_content,original.rich_content);
  assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
  const after=await f.snapshot();
  assert.equal(after.state.receipts[receiptKey(row.owner,args.request_id)].status,'completed');
  assert.deepEqual(await f.call(token,'start_timer',args),result);
  assert.deepEqual(row.time_entries,after.rows.find(x=>x.id===row.id).time_entries);
  assert.equal(f.pbCalls(),after.pbCalls);assert.equal(f.writes(),after.writes);
});
test('Original empty, absent and null history fallback still starts the first timer',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const kind of ['empty','absent','null']) {
    const row=await prepared(f,token),original=structuredClone(row);
    if(kind==='absent')delete row.time_entries;
    if(kind==='null')row.time_entries=null;
    const writes=f.writes();
    value(await f.call(token,'start_timer',{id:row.task_id,request_id:'first-'+kind}));
    assert.equal(row.time_entries.length,1);
    assert.deepEqual(row.time_entries[0],{id:row.time_entries[0].id,startedAt:fixedNow,endedAt:'',minutes:0});
    assert.equal(row.time_spent,original.time_spent);
    bytesEqual(row.rich_content,original.rich_content);
    assert.equal(f.writes(),writes+1);
  }
});
test('Already-running error keeps its original priority below, at and above the count boundary',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const count of [999,1000,1001]) {
    const row=await prepared(f,token,count);row.time_entries.at(-1).endedAt='';
    const before=await f.snapshot(),result=await f.call(token,'start_timer',{id:row.task_id});
    assert.equal(result.isError,true);assert.equal(result.content[0].text,'A timer is already running');
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
test('Saved-state refusal remains ahead of running and full-history checks',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const running of [false,true]) {
    const row=await prepared(f,token,1000);row.saved_at='2026-12-03T10:00:00.000Z';
    if(running)row.time_entries.at(-1).endedAt='';
    const before=await f.snapshot(),result=await f.call(token,'start_timer',{id:row.task_id});
    assert.equal(result.isError,true);
    assert.equal(result.content[0].text,'Return this saved item to a quadrant before starting a timer');
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
test('Missing and foreign timer rows stay inaccessible before the count guard',async t=>{
  const f=await fixture(t),a=await f.grant(),b=await f.grant('second@example.invalid');
  await prepared(f,a,999);const foreign=await prepared(f,b,1000);
  for(const id of ['missing-timer-task',foreign.task_id]) {
    const before=await f.snapshot(),result=await f.call(a,'start_timer',{id});
    assert.equal(result.isError,true);assert.equal(result.content[0].text,'Task not found in this account');
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
for(const count of [1000,1001])test('Stopping timer in history '+count+' preserves the original duration and note behavior',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,count);
  const running=row.time_entries.at(-1);
  running.startedAt='2026-12-04T11:58:30.000Z';running.endedAt='';running.minutes=0;
  const original=structuredClone(row),before=await f.snapshot();
  const args={id:row.task_id,request_id:'stop-full-'+count};
  if(count===1001)args.notes='עצירה 🙂 e\u0301';
  const result=await f.call(token,'stop_timer',args);
  assert.deepEqual(value(result),{taskId:row.task_id,stopped:true,totalMinutes:count});
  assert.equal(row.time_entries.length,count);
  assert.deepEqual(row.time_entries.slice(0,-1),original.time_entries.slice(0,-1));
  assert.deepEqual(row.time_entries.at(-1),{...original.time_entries.at(-1),endedAt:fixedNow,minutes:1,
    ...(args.notes!==undefined?{notes:args.notes}:{})});
  assert.deepEqual(row,{...original,time_entries:row.time_entries,time_spent:count,
    client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  bytesEqual(row.rich_content,original.rich_content);
  assert.equal(f.writes(),before.writes+1);
  const after=await f.snapshot();
  assert.deepEqual(await f.call(token,'stop_timer',args),result);
  assert.equal(f.pbCalls(),after.pbCalls);assert.equal(f.writes(),after.writes);
});
test('A definite cap receipt survives a later history change while a new request can start',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,1000);
  const args={id:row.task_id,request_id:'full-history-old'};
  const {result}=await capRefused(f,token,row,args);
  row.time_entries.pop(); // A later synthetic persisted-account edit outside this request.
  const before=await f.snapshot();
  assert.deepEqual(await f.call(token,'start_timer',args),result);
  const replay=await f.snapshot();
  assert.deepEqual(replay.rows,before.rows);assert.equal(replay.pbCalls,before.pbCalls);
  assert.equal(replay.patchAttempts,before.patchAttempts);
  value(await f.call(token,'start_timer',{...args,request_id:'full-history-new'}));
  assert.equal(row.time_entries.length,1000);
  assert.equal(f.writes(),before.writes+1);
});
test('Two concurrent starts at 999 keep the original single-winner version-CAS boundary',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,999);
  const original=structuredClone(row),before=await f.snapshot(),gate=f.armConcurrentReads(row.owner);
  const args=[0,1].map(i=>({id:row.task_id,request_id:'timer-race-'+i}));
  const results=await Promise.all(args.map(input=>f.call(token,'start_timer',input)));
  assert.equal(gate.finished,true);
  assert.deepEqual(gate.snapshots.map(x=>x.phase),[0,0,1,1]);
  assert.deepEqual(gate.snapshots.map(x=>x.items.find(x=>x.task_id===row.task_id).time_entries.length),[999,999,999,999]);
  const accepted=results.filter(x=>x.isError===false),rejected=results.filter(x=>x.isError===true);
  assert.equal(accepted.length,1);assert.equal(rejected.length,1);
  assert.deepEqual(value(accepted[0]),{taskId:row.task_id,started:true});
  assert.equal(rejected[0].content[0].text,'Conflict');
  assert.equal(row.time_entries.length,1000);
  assert.deepEqual(row.time_entries.slice(0,999),original.time_entries);
  assert.equal(row.time_entries.filter(x=>x.endedAt==='').length,1);
  assert.deepEqual(row,{...original,time_entries:row.time_entries,
    client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  bytesEqual(row.rich_content,original.rich_content);
  const after=await f.snapshot();
  assert.equal(after.writes,before.writes+1);
  assert.equal(after.patchAttempts,before.patchAttempts+2);
  assert.deepEqual(args.map(x=>after.state.receipts[receiptKey(row.owner,x.request_id)].status).sort(),['completed','failed']);
  const calls=f.pbCalls();
  for(let i=0;i<2;i++)assert.deepEqual(await f.call(token,'start_timer',args[i]),results[i]);
  assert.equal(f.pbCalls(),calls);assert.equal(f.writes(),after.writes);
});
