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
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-timer-legacy-null-'));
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



const fixedNow='2026-12-04T12:00:00.000Z';
const legacy=(kind,id='legacy',minutes=7)=>{
  const entry={id,startedAt:'2026-12-04T10:00:00.000Z',minutes,notes:'ישן 🙂 e\u0301'};
  if(kind==='null')entry.endedAt=null;
  return entry;
};
const active=(seconds=92.125)=>({
  id:'active',startedAt:new Date(Date.parse(fixedNow)-seconds*1000).toISOString(),
  endedAt:'',minutes:0,notes:'הערה מקורית e\u0301'
});
async function prepared(f,token,entries,timeSpent) {
  const row=await f.seed(token,{title:'Current timer history e\u0301',description:'תוכן קיים e\u0301',
    tags:['retained'],rich_source:'**תוכן קיים e\u0301**',rich_plain_text:'תוכן קיים e\u0301'});
  row.time_entries=structuredClone(entries);row.time_spent=timeSpent;
  row.focus_date='2026-12-04';row.focus_rank=2;
  row.subtasks=[{id:'kept-child',title:'ילד 🙂',completed:true}];
  row.dependencies=['kept-dependency'];
  return row;
}
const receiptKey=(owner,id)=>createHash('sha256').update(JSON.stringify([owner,id])).digest('hex');
function assertStoppedRow(row,original,total,notes) {
  const prior=original.time_entries.at(-1);
  const seconds=(Date.parse(fixedNow)-Date.parse(prior.startedAt))/1000;
  assert.deepEqual(row.time_entries.slice(0,-1),original.time_entries.slice(0,-1));
  bytesEqual(JSON.stringify(row.time_entries.slice(0,-1)),JSON.stringify(original.time_entries.slice(0,-1)));
  for(let i=0;i<original.time_entries.length-1;i++) {
    assert.equal(Object.hasOwn(row.time_entries[i],'endedAt'),Object.hasOwn(original.time_entries[i],'endedAt'));
    if(Object.hasOwn(original.time_entries[i],'endedAt'))
      assert.equal(row.time_entries[i].endedAt,original.time_entries[i].endedAt);
  }
  assert.deepEqual(row.time_entries.at(-1),{...prior,endedAt:fixedNow,minutes:Math.floor(seconds/60),
    ...(notes!==undefined?{notes}:{})});
  assert.deepEqual(row,{...original,time_entries:row.time_entries,time_spent:total,
    client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  assert.ok(Date.parse(row.client_updated_at)>Date.parse(original.client_updated_at));
  bytesEqual(row.rich_content,original.rich_content);
  bytesEqual(row.time_entries.at(-1).notes,notes===undefined?prior.notes:notes);
}
async function stopOnce(f,token,row,total,requestID,notes) {
  const original=structuredClone(row),before=await f.snapshot();
  const args={id:row.task_id,request_id:requestID,...(notes!==undefined?{notes}:{})};
  const response=await f.call(token,'stop_timer',args);
  assert.deepEqual(value(response),{taskId:row.task_id,stopped:true,totalMinutes:total});
  assertStoppedRow(row,original,total,notes);
  assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
  return {args,response,original};
}
for(const kind of ['omitted','null'])test('Legacy '+kind+' endedAt preserves seven completed minutes and exact history when a timer stops',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const [index,notes]of [[0,undefined],[1,'הערה חדשה 🙂 e\u0301']]) {
    const row=await prepared(f,token,[legacy(kind),active()],7);
    // Seven completed legacy minutes plus 92.125 seconds = eight whole minutes.
    await stopOnce(f,token,row,8,'legacy-'+kind+'-'+index,notes);
    assert.equal(Object.hasOwn(row.time_entries[0],'endedAt'),kind==='null');
    if(kind==='null')assert.equal(row.time_entries[0].endedAt,null);
  }
});
test('Mixed legacy null and omitted entries retain sum-then-floor across exact fractional durations',async t=>{
  const f=await fixture(t),token=await f.grant();
  const entries=[legacy('null','legacy-null',7),legacy('omitted','legacy-omitted',3),
    {id:'exact-thirty',startedAt:'2026-12-04T10:00:00.000Z',endedAt:'2026-12-04T10:00:30.000Z',minutes:0,notes:'שלושים'},
    {id:'exact-thirty-five',startedAt:'2026-12-04T10:01:00.000Z',endedAt:'2026-12-04T10:01:35.000Z',minutes:0,notes:'שלושים וחמש'},
    active(55)];
  const row=await prepared(f,token,entries,11);
  // 7 + 3 legacy minutes, then 30 + 35 + 55 exact seconds = twelve, not ten.
  await stopOnce(f,token,row,12,'mixed-legacy-fractions');
});
test('Exact endedAt durations keep their original authority over floored minute fields',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await prepared(f,token,[
    {id:'exact-completed',startedAt:'2026-12-04T10:00:00.000Z',endedAt:'2026-12-04T10:02:10.000Z',minutes:2,notes:'130 seconds'},
    active(55)],2);
  // 130 + 55 seconds = three whole minutes; do not sum per-entry floors.
  await stopOnce(f,token,row,3,'exact-authority');
});
test('Legacy null and omitted end times alone do not masquerade as an explicitly running timer',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await prepared(f,token,[legacy('null','null-only',7),legacy('omitted','omitted-only',3)],10);
  const before=await f.snapshot(),response=await f.call(token,'stop_timer',{id:row.task_id});
  assert.equal(response.isError,true);assert.equal(response.content[0].text,'No timer is running');
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);
  assert.deepEqual(after.state.receipts,before.state.receipts);
  assert.equal(Object.keys(after.state.audit).length,Object.keys(before.state.audit).length+2);
});
test('A completed stop receipt replays its preserved legacy total after a later acknowledged edit',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await prepared(f,token,[legacy('null'),active()],7);
  const {args,response}=await stopOnce(f,token,row,8,'stable-null-stop','שמירה 🙂');
  let snap=await f.snapshot();
  assert.equal(snap.state.receipts[receiptKey(row.owner,args.request_id)].status,'completed');
  value(await f.call(token,'update_task',{id:row.task_id,title:'A later acknowledged edit',request_id:'later-title'}));
  const before=await f.snapshot();
  assert.deepEqual(await f.call(token,'stop_timer',args),response);
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);assert.equal(after.pbCalls,before.pbCalls);
  assert.deepEqual(after.state.receipts,before.state.receipts);assert.deepEqual(after.state.audit,before.state.audit);
  assert.equal(row.title,'A later acknowledged edit');assert.equal(row.time_spent,8);
  assert.equal(row.time_entries[0].endedAt,null);
});
test('Missing and foreign timer histories retain original account isolation and no row effects',async t=>{
  const f=await fixture(t),a=await f.grant(),b=await f.grant('second@example.invalid');
  await prepared(f,a,[legacy('null'),active()],7);
  const foreign=await prepared(f,b,[legacy('null'),active()],7);
  for(const id of ['missing-legacy-timer',foreign.task_id]) {
    const before=await f.snapshot(),response=await f.call(a,'stop_timer',{id});
    assert.equal(response.isError,true);assert.equal(response.content[0].text,'Task not found in this account');
    const after=await f.snapshot();
    assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
    assert.equal(after.patchAttempts,before.patchAttempts);
  }
});
