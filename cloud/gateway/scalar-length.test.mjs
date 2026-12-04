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
const scalarCases=[
  {label:'create title',tool:'create_task',field:'title',max:80,first:41},
  {label:'update title',tool:'update_task',field:'title',max:80,first:41},
  {label:'create description',tool:'create_task',field:'description',max:600,first:301},
  {label:'update description',tool:'update_task',field:'description',max:600,first:301},
  {label:'create tag',tool:'create_task',field:'tags',max:30,first:16},
  {label:'update tag',tool:'update_task',field:'tags',max:30,first:16},
  {label:'bulk tag',tool:'bulk_add_tags',field:'tags',max:30,first:16},
  {label:'subtask title',tool:'add_subtask',field:'title',max:100,first:51},
  {label:'timer notes',tool:'stop_timer',field:'notes',max:200,first:101},
  {label:'search query',tool:'list_tasks',field:'query',max:200,first:101}
];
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
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-scalar-length-'));
  let app,pb,writes=0,pbCalls=0,serial=0;
  const rows=new Map(),tokens=new Map(),fixtureErrors=[];
  t.after(async()=>{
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
      if(req.url.startsWith('/api/collections/tasks/records')&&req.method==='GET')
        return reply(200,{items:[...rows.values()].filter(row=>row.owner===owner),totalPages:1});
      if(req.url==='/api/collections/tasks/records'&&req.method==='POST') {
        assert.equal(body.owner,owner);
        const row={...body,id:'record'+String(++serial).padStart(10,'0')};
        rows.set(row.id,row);writes++;return reply(200,row);
      }
      if(req.url.startsWith('/api/gsd/tasks/')&&req.method==='PATCH') {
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
    rows:structuredClone([...rows.values()]),writes,pbCalls,
    disk:await fs.readFile(path.join(stateDir,'gateway-state.json'),'utf8')
  });
  return {grant,call,rpc,seed,row,rows,snapshot,writes:()=>writes,pbCalls:()=>pbCalls};
}

async function operation(f,token,entry,text) {
  const fieldValue=entry.field==='tags'?[text]:text;
  if(entry.tool==='create_task')return {args:{title:'Scalar fixture',[entry.field]:fieldValue}};
  if(entry.tool==='list_tasks') {
    const row=await f.seed(token,{description:text});
    return {row,args:{query:text}};
  }
  const row=await f.seed(token,{tags:['retained'],rich_source:'טקסט קיים\n\n**Keep**',
    rich_plain_text:'טקסט קיים Keep'});
  const rich=row.rich_content;
  assert.equal(typeof rich,'string');
  let args={id:row.task_id,[entry.field]:fieldValue};
  if(entry.tool==='bulk_add_tags')args={ids:[row.task_id],tags:[text]};
  if(entry.tool==='stop_timer')value(await f.call(token,'start_timer',{id:row.task_id}));
  return {row,args,rich};
}
function persistedText(entry,row) {
  if(entry.tool==='add_subtask')return row.subtasks.at(-1).title;
  if(entry.tool==='stop_timer')return row.time_entries.at(-1).notes;
  if(entry.field==='tags')return row.tags.at(-1);
  return row[entry.field];
}
async function rejectedWithoutEffects(f,token,tool,args) {
  const before=await f.snapshot(),result=await f.call(token,tool,args);
  assert.equal(result.isError,true);
  assert.equal(result.content[0].text,'Invalid tool or parameters');
  assert.deepEqual(await f.snapshot(),before,'Schema rejection must precede storage, audit, and request receipt');
}

for(const entry of scalarCases)test('Valid supplementary text: '+entry.label+' uses its original scalar limit',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const count of [entry.first,entry.max]) {
    const text='🙂'.repeat(count),op=await operation(f,token,entry,text);
    const args={...op.args,...(entry.tool==='list_tasks'?{}:{request_id:entry.label.replaceAll(' ','-')+'-'+count})};
    const before=f.writes(),result=await f.call(token,entry.tool,args),accepted=value(result);
    if(entry.tool==='list_tasks') {
      assert.ok(accepted.tasks.some(row=>row.task_id===op.row.task_id||row.id===op.row.task_id));
      assert.equal(f.writes(),before);
    } else {
      const row=op.row||f.row(accepted.taskId);
      assert.ok(row);bytesEqual(persistedText(entry,row),text);
      if(op.rich!==undefined)bytesEqual(row.rich_content,op.rich);
      assert.equal(f.writes(),before+1);
      assert.deepEqual(await f.call(token,entry.tool,args),result,'Identical request must replay its receipt');
      assert.equal(f.writes(),before+1);
    }
    if(entry.tool!=='list_tasks') {
      await rejectedWithoutEffects(f,token,entry.tool,{...args,[entry.field]:entry.field==='tags'?['🙂'.repeat(entry.max+1)]:'🙂'.repeat(entry.max+1),
        request_id:'rejected-'+entry.label.replaceAll(' ','-')+'-'+count});
    }
  }
});

test('Original ASCII minima, maxima, and ordinary type rejection remain unchanged for every text site',async t=>{
  const f=await fixture(t),token=await f.grant();
  for(const entry of scalarCases) {
    const text='a'.repeat(entry.max),op=await operation(f,token,entry,text);
    value(await f.call(token,entry.tool,op.args));
    for(const invalid of ['', 'b'.repeat(entry.max+1), null, 3]) {
      const args={...op.args,[entry.field]:entry.field==='tags'?[invalid]:invalid};
      await rejectedWithoutEffects(f,token,entry.tool,args);
    }
  }
});

test('Decomposed accents count as separate scalars and their original UTF8 bytes survive',async t=>{
  const f=await fixture(t),token=await f.grant();
  const title='e\u0301'.repeat(40);
  const created=value(await f.call(token,'create_task',{title,request_id:'decomposed-title'}));
  bytesEqual(f.row(created.taskId).title,title);
  await rejectedWithoutEffects(f,token,'create_task',{title:title+'x',request_id:'decomposed-over-limit'});
  const mixed='עברית \u05e9\u05c1\u05b8לוֹם 🙂 e\u0301';
  const updated=value(await f.call(token,'update_task',{id:created.taskId,title:mixed,description:mixed,
    tags:[mixed],request_id:'mixed-rtl-bytes'}));
  assert.equal(updated.updated,true);
  const row=f.row(created.taskId);
  for(const actual of [row.title,row.description,row.tags[0]])bytesEqual(actual,mixed);
});

test('Omitted optional text stays supported while empty optional strings retain original rejection',async t=>{
  const f=await fixture(t),token=await f.grant();
  const row=await f.seed(token);
  assert.equal(row.description,'');assert.deepEqual(row.tags,[]);
  value(await f.call(token,'update_task',{id:row.task_id,important:false}));
  value(await f.call(token,'start_timer',{id:row.task_id}));
  value(await f.call(token,'stop_timer',{id:row.task_id}));
  assert.equal(Object.hasOwn(row.time_entries.at(-1),'notes'),false);
  for(const [tool,args] of [
    ['create_task',{title:''}],['create_task',{title:'Valid',description:''}],
    ['update_task',{id:row.task_id,description:''}],['update_task',{id:row.task_id,tags:['']}],
    ['list_tasks',{query:''}],['stop_timer',{id:row.task_id,notes:''}]
  ])await rejectedWithoutEffects(f,token,tool,args);
});

test('Identifiers, dates, rich arguments, enum strings and collection bounds retain their existing checks',async t=>{
  const f=await fixture(t),token=await f.grant(),row=await f.seed(token);
  for(const [tool,args] of [
    ['get_task',{id:'🙂'.repeat(65)}],
    ['update_task',{id:row.task_id,title:'Valid',request_id:'🙂'.repeat(65)}],
    ['update_task',{id:row.task_id,due_at:'🙂'.repeat(26)}],
    ['set_focus',{id:row.task_id,date:'🙂'.repeat(6),rank:1}],
    ['list_tasks',{status:'🙂'}],
    ['update_task',{id:row.task_id,tags:Array.from({length:21},(_,i)=>'tag-'+i)}],
    ['bulk_add_tags',{ids:Array(101).fill(row.task_id),tags:['tag']}],
    ['set_rich_content',{id:row.task_id,source:'🙂'.repeat(32769)}]
  ])await rejectedWithoutEffects(f,token,tool,args);
});

test('Changed text cannot reuse a completed request ID and foreign account rows remain isolated',async t=>{
  const f=await fixture(t),a=await f.grant(),b=await f.grant('second@example.invalid');
  const own=await f.seed(a,{title:'דו״ח 🙂 e\u0301',request_id:'stable-text'});
  const foreign=await f.seed(b,{title:'פרטי',rich_source:'**Private**',rich_plain_text:'Private'});
  const original=structuredClone([...f.rows.values()]),writes=f.writes();
  const conflict=await f.call(a,'create_task',{title:'Changed',request_id:'stable-text'});
  assert.equal(conflict.isError,true);assert.match(conflict.content[0].text,/request_id_conflict/);
  const denied=await f.call(a,'update_task',{id:foreign.task_id,title:'Changed'});
  assert.equal(denied.isError,true);assert.match(denied.content[0].text,/not found in this account/i);
  const listed=value(await f.call(a,'list_tasks',{}));
  assert.ok(listed.tasks.some(row=>row.task_id===own.task_id||row.id===own.task_id));
  assert.ok(!listed.tasks.some(row=>row.task_id===foreign.task_id||row.id===foreign.task_id));
  assert.equal(f.writes(),writes);assert.deepEqual([...f.rows.values()],original);
});
