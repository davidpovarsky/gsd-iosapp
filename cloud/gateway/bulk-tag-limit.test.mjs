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
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-bulk-tag-limit-'));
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


// Bulk failures are handled results: the original MCP wrapper marks their
// response isError while the request ledger persists the completed result.
const bulkValue=result=>{
  const body=JSON.parse(result.content[0].text);
  assert.equal(result?.isError,Boolean(body.failures?.length),JSON.stringify(result));
  return body;
};
const limitMessage='A task can have at most 20 tags.';
const tags=count=>Array.from({length:count},(_,i)=>'tag-'+String(i).padStart(2,'0'));
async function prepared(f,token,count=0) {
  const row=await f.seed(token,{title:'Current batch task e\u0301',
    description:'שימור e\u0301 Current',tags:[],
    rich_source:'**שימור e\u0301**\n\nCurrent',rich_plain_text:'שימור e\u0301 Current'});
  row.tags=tags(count);row.focus_date='2026-12-04';row.focus_rank=7;
  row.subtasks=[{id:'old-child',title:'ילד 🙂',completed:true}];
  row.dependencies=['old-dependency'];
  row.time_entries=[{id:'old-timer',startedAt:'2026-06-01T10:00:00.000Z',
    endedAt:'2026-06-01T10:02:00.000Z',minutes:2,notes:'מקור e\u0301'}];
  row.time_spent=2;
  return row;
}
const receiptKey=(owner,id)=>createHash('sha256').update(JSON.stringify([owner,id])).digest('hex');
async function assertCompletedReplay(f,token,owner,args,response,tool='bulk_add_tags') {
  const before=await f.snapshot(),receipt=before.state.receipts[receiptKey(owner,args.request_id)];
  assert.equal(receipt.status,'completed','Handled bulk failures retain the normal completed request receipt');
  assert.ok(receipt.result);
  assert.deepEqual(await f.call(token,tool,args),response);
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);assert.equal(after.pbCalls,before.pbCalls);
  assert.deepEqual(after.state.receipts,before.state.receipts);assert.deepEqual(after.state.audit,before.state.audit);
}
function assertTagOnlyUpdate(row,original,expected) {
  assert.deepEqual(row.tags,expected);
  assert.deepEqual(row,{...original,tags:expected,client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  assert.ok(Date.parse(row.client_updated_at)>Date.parse(original.client_updated_at));
  bytesEqual(row.rich_content,original.rich_content);
}
async function refusedRow(f,token,row,added,requestID) {
  const before=await f.snapshot(),args={ids:[row.task_id],tags:added,request_id:requestID};
  const response=await f.call(token,'bulk_add_tags',args),body=bulkValue(response);
  assert.deepEqual(body,{completedIds:[],failures:[{id:row.task_id,message:limitMessage}],partial:true});
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows,'No task or rich/history byte changes on a rejected row');
  assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts,'Per-row refusal must precede PATCH');
  assert.ok(after.pbCalls>before.pbCalls,'Original current-account lookup still executes');
  assert.equal(Object.keys(after.state.receipts).length,Object.keys(before.state.receipts).length+1);
  await assertCompletedReplay(f,token,row.owner,args,response);
  return {response,args};
}
for(const count of [20,21])test('Current tag count '+count+' reports a per-row limit failure with a normal replayable bulk receipt',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,count);
  await refusedRow(f,token,row,['new-tag'],'tag-cap-'+count);
});
test('A current 19-tag row rejects two new tags because the resulting union exceeds 20',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,19);
  await refusedRow(f,token,row,['new-one','new-two'],'nineteen-plus-two');
});
test('Mixed bulk failures preserve full rows and continue through missing and foreign IDs to later eligible rows',async t=>{
  const f=await fixture(t),a=await f.grant(),b=await f.grant('second@example.invalid');
  const full=await prepared(f,a,20),eligible=await prepared(f,a,19),foreign=await prepared(f,b,0),later=await prepared(f,a,0);
  const before=await f.snapshot(),originals=[full,eligible,foreign,later].map(x=>structuredClone(x));
  const args={ids:[full.task_id,'missing-bulk-task',eligible.task_id,foreign.task_id,later.task_id],
    tags:['new-tag'],request_id:'mixed-tags'};
  const response=await f.call(a,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{
    completedIds:[eligible.task_id,later.task_id],
    failures:[{id:full.task_id,message:limitMessage},
      {id:'missing-bulk-task',message:'Task not found in this account'},
      {id:foreign.task_id,message:'Task not found in this account'}],partial:true
  });
  assert.deepEqual(full,originals[0]);assert.deepEqual(foreign,originals[2]);
  assertTagOnlyUpdate(eligible,originals[1],[...originals[1].tags,'new-tag']);
  assertTagOnlyUpdate(later,originals[3],['new-tag']);
  assert.equal(f.writes(),before.writes+2);assert.equal(f.patchAttempts(),before.patchAttempts+2);
  await assertCompletedReplay(f,a,full.owner,args,response);
});
test('Tags 19 to 20 preserve first occurrence order, valid text bytes and unrelated task state',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,19);
  row.completed=true;row.completed_at='2026-12-03T10:00:00.000Z';
  const original=structuredClone(row),before=await f.snapshot();
  const args={ids:[row.task_id],tags:['חדש 🙂 e\u0301'],request_id:'last-tag'};
  const response=await f.call(token,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
  assertTagOnlyUpdate(row,original,[...original.tags,args.tags[0]]);
  bytesEqual(row.tags.at(-1),args.tags[0]);
  assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
  await assertCompletedReplay(f,token,row.owner,args,response);
});
test('Duplicate and empty incoming tags at the valid cap retain the original timestamped write',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,20);
  for(const [index,added] of [[0,[row.tags[0],row.tags[0]]],[1,[]]]) {
    const original=structuredClone(row),before=await f.snapshot();
    const args={ids:[row.task_id],tags:added,request_id:'existing-tags-'+index};
    const response=await f.call(token,'bulk_add_tags',args);
    assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
    assertTagOnlyUpdate(row,original,original.tags);
    assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
    await assertCompletedReplay(f,token,row.owner,args,response);
  }
});
test('Existing Set consolidation of a legacy duplicated array occurs before the final-count guard',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,19);
  const unique=[...row.tags];row.tags.push(...unique.slice(0,5),unique[0]);
  assert.equal(row.tags.length,25);
  const original=structuredClone(row),before=await f.snapshot();
  const response=await f.call(token,'bulk_add_tags',{ids:[row.task_id],tags:['new-tag'],request_id:'legacy-duplicates'});
  assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
  assertTagOnlyUpdate(row,original,[...unique,'new-tag']);
  assert.equal(f.writes(),before.writes+1);
});
test('Legacy tag variants follow the original native canonical contract on an explicit bulk write',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  row.tags=['Work','work','e\u0301','é','עברית'];
  const original=structuredClone(row);
  const response=await f.call(token,'bulk_add_tags',{ids:[row.task_id],tags:['Work','חדש 🙂','e\u0301']});
  assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
  const expected=['work','e\u0301','עברית','חדש 🙂'];
  assertTagOnlyUpdate(row,original,expected);
  for(let i=0;i<expected.length;i++)bytesEqual(row.tags[i],expected[i]);
});
test('An empty ID batch retains the original empty success and request replay',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,20);
  const before=await f.snapshot(),args={ids:[],tags:['new-tag'],request_id:'empty-batch'};
  const response=await f.call(token,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{completedIds:[],failures:[],partial:false});
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);
  await assertCompletedReplay(f,token,row.owner,args,response);
});
test('A mixed completed receipt preserves its original partial result after a later count change',async t=>{
  const f=await fixture(t),token=await f.grant(),full=await prepared(f,token,20),eligible=await prepared(f,token,19);
  const args={ids:[full.task_id,eligible.task_id],tags:['new-tag'],request_id:'old-partial'};
  const response=await f.call(token,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{completedIds:[eligible.task_id],failures:[{id:full.task_id,message:limitMessage}],partial:true});
  full.tags.pop();full.client_updated_at=new Date(Date.parse(full.client_updated_at)+1).toISOString();
  const before=await f.snapshot();
  await assertCompletedReplay(f,token,full.owner,args,response);
  assert.deepEqual((await f.snapshot()).rows,before.rows);
  const next=bulkValue(await f.call(token,'bulk_add_tags',{ids:[full.task_id],tags:['new-tag'],request_id:'new-after-partial'}));
  assert.deepEqual(next,{completedIds:[full.task_id],failures:[],partial:false});
  assert.equal(full.tags.length,20);assert.equal(eligible.tags.length,20);
  assert.equal(f.writes(),before.writes+1);
});
test('An all-failed multi-row batch still records each failure and completes the ordinary receipt',async t=>{
  const f=await fixture(t),token=await f.grant(),a=await prepared(f,token,20),b=await prepared(f,token,21);
  const before=await f.snapshot(),args={ids:[a.task_id,b.task_id],tags:['new-tag'],request_id:'all-failed'};
  const response=await f.call(token,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{completedIds:[],
    failures:[{id:a.task_id,message:limitMessage},{id:b.task_id,message:limitMessage}],partial:true});
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);
  await assertCompletedReplay(f,token,a.owner,args,response);
});
test('Two concurrent final-slot bulk additions preserve original per-row Conflict and completed receipts',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token,19);
  const original=structuredClone(row),before=await f.snapshot(),gate=f.armConcurrentReads(row.owner);
  const args=[0,1].map(i=>({ids:[row.task_id],tags:['race-'+i],request_id:'bulk-race-'+i}));
  const responses=await Promise.all(args.map(input=>f.call(token,'bulk_add_tags',input)));
  const results=responses.map(bulkValue);
  assert.equal(gate.finished,true);
  assert.deepEqual(gate.snapshots.map(x=>x.phase),[0,0,1,1]);
  assert.deepEqual(gate.snapshots.map(x=>x.items.find(x=>x.task_id===row.task_id).tags.length),[19,19,19,19]);
  const wins=results.map((result,index)=>({result,index})).filter(x=>!x.result.partial);
  const losses=results.filter(x=>x.partial);
  assert.equal(wins.length,1);assert.equal(losses.length,1);
  assert.deepEqual(wins[0].result,{completedIds:[row.task_id],failures:[],partial:false});
  assert.deepEqual(losses[0],{completedIds:[],failures:[{id:row.task_id,message:'Conflict'}],partial:true});
  assertTagOnlyUpdate(row,original,[...original.tags,args[wins[0].index].tags[0]]);
  assert.equal(row.tags.length,20);
  const after=await f.snapshot();
  assert.equal(after.writes,before.writes+1);assert.equal(after.patchAttempts,before.patchAttempts+2);
  assert.deepEqual(args.map(input=>after.state.receipts[receiptKey(row.owner,input.request_id)].status),['completed','completed']);
  for(let i=0;i<2;i++)await assertCompletedReplay(f,token,row.owner,args[i],responses[i]);
});
test('Original incoming-array maximum remains 20 and rejects 21 before storage or request effects',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  assert.deepEqual(bulkValue(await f.call(token,'bulk_add_tags',{ids:[row.task_id],tags:tags(20)})),
    {completedIds:[row.task_id],failures:[],partial:false});
  assert.deepEqual(row.tags,tags(20));
  const before=await f.snapshot(),response=await f.call(token,'bulk_add_tags',{
    ids:[row.task_id],tags:tags(21),request_id:'invalid-input-count'});
  assert.equal(response.isError,true);assert.equal(response.content[0].text,'Invalid tool or parameters');
  assert.deepEqual(await f.snapshot(),before);
});

const canonicalTagCases=[
  {name:'case variants of the twentieth tag keep the original capacity',
    stored:[...tags(19),'work'],added:['WORK','Work'],expected:[...tags(19),'work']},
  {name:'new and retained spellings follow native lowercase first-occurrence order',
    stored:['Keep'],added:['New','KEEP','Work','new'],expected:['keep','new','work']},
  {name:'legacy case variants consolidate before final-count validation',
    stored:[...tags(18),'Work','work'],added:['NEW'],expected:[...tags(18),'work','new']},
  {name:'Swift canonical Unicode equality preserves the first lowercase bytes',
    stored:['E\u0301','é','עברית','straße'],added:['É','STRASSE','Work','WORK'],
    expected:['e\u0301','עברית','straße','strasse','work']}
];
for(const sample of canonicalTagCases)test('Native tag contract: '+sample.name,async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  row.tags=[...sample.stored];
  const original=structuredClone(row),before=await f.snapshot();
  const args={ids:[row.task_id],tags:sample.added,request_id:'canonical-tags'};
  const response=await f.call(token,'bulk_add_tags',args);
  assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
  assertTagOnlyUpdate(row,original,sample.expected);
  for(let i=0;i<sample.expected.length;i++)bytesEqual(row.tags[i],sample.expected[i]);
  assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
  await assertCompletedReplay(f,token,row.owner,args,response);
});
test('Tag reads preserve remote spellings without performing normalization writes',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  row.tags=['Work','work','E\u0301','é'];
  const before=await f.snapshot();
  assert.deepEqual(value(await f.call(token,'list_tags',{})).tags,[...row.tags].sort());
  const after=await f.snapshot();
  assert.deepEqual(after.rows,before.rows);assert.equal(after.writes,before.writes);
  assert.equal(after.patchAttempts,before.patchAttempts);
});

const nativeTagOracle=JSON.parse(await fs.readFile(
  new URL('./fixtures/native-tag-canonicalization.json',import.meta.url),'utf8'));
for(const [index,sample] of nativeTagOracle.cases.entries())
  test('Original Swift tag oracle '+(index+1)+' survives the public write path byte-for-byte',async t=>{
    const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
    const split=Math.floor(sample.input.length/2);
    row.tags=sample.input.slice(0,split);
    const original=structuredClone(row),before=await f.snapshot();
    const args={ids:[row.task_id],tags:sample.input.slice(split),request_id:'swift-oracle-'+index};
    const response=await f.call(token,'bulk_add_tags',args);
    assert.deepEqual(bulkValue(response),{completedIds:[row.task_id],failures:[],partial:false});
    assertTagOnlyUpdate(row,original,sample.output);
    assert.deepEqual(row.tags.map(tag=>[...Buffer.from(tag,'utf8')]),sample.utf8);
    assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
    await assertCompletedReplay(f,token,row.owner,args,response);
  });
for(const stored of [['Keep',null],'Keep'])
  test('Malformed legacy tags are preserved with ordinary per-row partial failure: '+JSON.stringify(stored),async t=>{
    const f=await fixture(t),token=await f.grant(),bad=await prepared(f,token),valid=await prepared(f,token);
    bad.tags=stored;valid.tags=['Keep'];
    const originalBad=structuredClone(bad),originalValid=structuredClone(valid),before=await f.snapshot();
    const args={ids:[bad.task_id,valid.task_id],tags:['WORK'],request_id:'malformed-tags'};
    const response=await f.call(token,'bulk_add_tags',args);
    assert.deepEqual(bulkValue(response),{completedIds:[valid.task_id],failures:[
      {id:bad.task_id,message:'Stored task tags must be an array of strings.'}],partial:true});
    assert.deepEqual(bad,originalBad);assertTagOnlyUpdate(valid,originalValid,['keep','work']);
    assert.equal(f.writes(),before.writes+1);assert.equal(f.patchAttempts(),before.patchAttempts+1);
    await assertCompletedReplay(f,token,bad.owner,args,response);
  });

for(const tool of ['create_task','update_task'])
  for(const index of [1,2,6,10])
    test(tool+' explicitly authored tags follow original Swift oracle '+(index+1),async t=>{
      const sample=nativeTagOracle.cases[index],f=await fixture(t),token=await f.grant();
      let row,original,args;
      if(tool==='update_task'){
        row=await prepared(f,token);row.tags=['Legacy','legacy','OLD'];
        original=structuredClone(row);
        args={id:row.task_id,tags:sample.input,request_id:tool+'-oracle-'+index};
      }else{
        args={title:'Title stays MIXED שלום',description:'Keep É e\u0301',
          rich_source:'**Keep É e\u0301**',rich_plain_text:'Keep É e\u0301',
          tags:sample.input,request_id:tool+'-oracle-'+index};
      }
      const before=await f.snapshot(),response=await f.call(token,tool,args),result=value(response);
      if(tool==='create_task'){
        assert.equal(result.created,true);row=f.row(result.taskId);
        assert.equal(row.title,args.title);assert.equal(row.description,args.description);
        bytesEqual(JSON.parse(row.rich_content).source,args.rich_source);
        bytesEqual(JSON.parse(row.rich_content).plainText,args.rich_plain_text);
        assert.equal(f.patchAttempts(),before.patchAttempts);
      }else{
        assert.equal(result.updated,true);assertTagOnlyUpdate(row,original,sample.output);
        assert.equal(f.patchAttempts(),before.patchAttempts+1);
      }
      assert.deepEqual(row.tags,sample.output);
      assert.deepEqual(row.tags.map(tag=>[...Buffer.from(tag,'utf8')]),sample.utf8);
      assert.equal(f.writes(),before.writes+1);
      await assertCompletedReplay(f,token,row.owner,args,response,tool);
    });
test('Create retains omitted and explicitly empty tag defaults',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const input of [{}, {tags:[]}]){
    const before=await f.snapshot(),row=await f.seed(token,input);
    assert.deepEqual(row.tags,[]);assert.equal(f.writes(),before.writes+1);
  }
});
test('An unrelated update keeps legacy tag bytes; an explicit empty array clears only tags',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await prepared(f,token);
  row.tags=['Work','work','e\u0301','é'];const original=structuredClone(row);
  const response=await f.call(token,'update_task',{id:row.task_id,title:'Renamed only'});
  assert.equal(value(response).updated,true);
  assert.deepEqual(row.tags,original.tags);bytesEqual(row.rich_content,original.rich_content);
  assert.deepEqual(row,{...original,title:'Renamed only',client_updated_at:row.client_updated_at,device_id:'chatgpt-cloud'});
  const beforeClear=structuredClone(row),args={id:row.task_id,tags:[],request_id:'clear-authored-tags'};
  const clear=await f.call(token,'update_task',args);assert.equal(value(clear).updated,true);
  assertTagOnlyUpdate(row,beforeClear,[]);
  await assertCompletedReplay(f,token,row.owner,args,clear,'update_task');
});
for(const tool of ['create_task','update_task'])
  test(tool+' retains its original 20-input bound before any tag canonicalization',async t=>{
    const f=await fixture(t),token=await f.grant(),existing=tool==='update_task'?await prepared(f,token):null;
    const args=tool==='create_task'?{title:'Original input cap'}:{id:existing.task_id};
    const response=await f.call(token,tool,{...args,tags:tags(20)});
    const result=value(response),row=existing||f.row(result.taskId);
    assert.deepEqual(row.tags,tags(20));
    const before=await f.snapshot();
    const refused=await f.call(token,tool,{...args,tags:Array(21).fill('SAME'),request_id:'too-many-'+tool});
    assert.equal(refused.isError,true);assert.equal(refused.content[0].text,'Invalid tool or parameters');
    assert.deepEqual(await f.snapshot(),before);
  });
