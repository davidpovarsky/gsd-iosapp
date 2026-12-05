// External evidence harness. It never imports a server, opens a database or
// controls a service. The original isolated clients and immutable source hashes
// are recorded below; shared-process restart/encrypted-state checks are omitted.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import {createHash, randomBytes, randomUUID} from 'node:crypto';
import {parseArgs} from 'node:util';
import {fileURLToPath} from 'node:url';

const CONFIG = {
  gsd: {
    endpoint: 'https://torah-social.tail0a6c7d.ts.net:10000/gsd-cloud',
    clientBaseSourceRevision: '0d0a1a055e5cd471606cccf94fc53d850aee8668',
    originalClient: 'cloud/gateway/live-acceptance.mjs',
    originalClientSHA256: '4cd8719d83839ad5258d0cf3e2d84cce25dd8d3e0b4a2b77ab12f2cc5ac495ad',
    toolCount: 24
  },
  lorvex: {
    endpoint: 'https://torah-social.tail0a6c7d.ts.net:10000/cloud',
    clientBaseSourceRevision: '06ab4b5bea4391253794a785a6e708a943c23f58',
    originalClient: 'cloud/live-acceptance.mjs',
    originalClientSHA256: 'dedad76edef9139e068377212152496a54ba57a260467d9866f69031ce27a351',
    toolCount: 28
  }
};
const SDK = 'f94d954488fc541da238592d45ffdee00c8bd3ef';
const SHA = value => createHash('sha256').update(value).digest('hex');
const iso = () => new Date().toISOString();
const {values: opts} = parseArgs({options: {
  app: {type:'string'}, output: {type:'string'}, execute: {type:'boolean'},
  'http-cleanup-only': {type:'boolean'}, finalize: {type:'boolean'},
  'operator-receipt': {type:'string'}, 'activation-receipt': {type:'string'}
}});
assert.equal(opts.app,'gsd','This successor qualifies only the GSD planning deployment');
assert.ok(opts.output, 'An exclusively owned --output directory is required');
const config = CONFIG[opts.app], output = path.resolve(opts.output);
const phases = ['execute','http-cleanup-only','finalize'].filter(k => opts[k]);
assert.ok(phases.length <= 1, 'Choose one phase');
const plan = {
  mode: 'actual-production-endpoint', app: opts.app, ...config, sdkRevision:SDK,
  accounts:2, newSyntheticAccountsOnly:true, endpointOverrideAllowed:false,
  mainMaximumSeconds:480, cleanupMaximumSeconds:120, requestMaximumSeconds:15,
  responseMaximumBytes:2*1024*1024, requestMaximumCount:200,
  operatorCleanupRequired:true, productionActionsPerformed:false,
  activationWitnessRequired:{app:opts.app,endpoint:config.endpoint,activated:true,
    sourceRevision:'exact deployed 40-character Git revision',sdkRevision:SDK,
    runtimeManifestSHA256:'exact installed runtime manifest SHA256'},
  omittedSharedProductionChecks:[
    'No local or shared service restart; no restart-durability claim',
    'No private gateway-state/encryption inspection during HTTP acceptance',
    'No new native UI claim; this proves real public HTTP/MCP/native-sync boundaries'
  ],
  cleanup:opts.app==='gsd'
    ? 'Authenticated account DELETE204; revoke fixture grants; stopped-gateway exact DCR/state cleanup'
    : 'Revoke fixture native/OAuth sessions; separate exact-account SQLite transaction, not HTTP204'
};
if (!phases.length) { console.log(JSON.stringify(plan,null,2)); process.exit(0); }

const journalPath=path.join(output,'recovery.private.json');
let ctx, secrets=new Set(), active=new Set(), interrupted=false;
const secret=v=>{if(typeof v==='string'&&v.length>5)secrets.add(v);return v;};
function collectSecrets(value) {
  if(!value||typeof value!=='object')return;
  for(const [k,v] of Object.entries(value)){
    if(/password|token|verifier|code$/i.test(k)&&typeof v==='string')secret(v);
    else if(v&&typeof v==='object')collectSecrets(v);
  }
}
function scrub(value) {
  let text=String(value??'');
  for(const s of secrets)text=text.split(s).join('[REDACTED]');
  return text.replace(/\bBearer\s+\S+/gi,'Bearer [REDACTED]')
    .replace(/\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g,'[REDACTED_JWT]')
    .slice(0,1200);
}
async function atomicJSON(file,value) {
  const temp=file+'.tmp';
  const handle=await fs.open(temp,'w',0o600);
  try { await handle.writeFile(JSON.stringify(value,null,2)+'\n'); await handle.sync(); }
  finally { await handle.close(); }
  await fs.rename(temp,file);
  const directory=await fs.open(path.dirname(file),'r');
  try { await directory.sync(); } finally { await directory.close(); }
}
async function persist() { await atomicJSON(journalPath,ctx); }
async function writeNew(name,value) {
  const p=path.join(output,name);
  await fs.writeFile(p,JSON.stringify(value,null,2)+'\n',{flag:'wx',mode:0o600});
  return {path:p,sha256:SHA(await fs.readFile(p))};
}
const requestID = label => ctx.runID.replaceAll('-','')+'-'+label;
const future = days => new Date(ctx.startedMs+days*86400000).toISOString();
async function request(route,body,token,{form=false,method}={}) {
  assert.ok(route.startsWith('/')&&!route.startsWith('//')&&!route.includes('://'));
  if(interrupted&&ctx.phase==='scenario')throw Error('Interrupted; preserving cleanup phase');
  const countLimit=ctx.phase==='scenario'?160:200;
  assert.ok(ctx.events.length<countLimit,'Bounded request count exhausted');
  const remaining=ctx.deadline-Date.now();
  assert.ok(remaining>0,'Bounded phase deadline exhausted');
  const abort=new AbortController(), timeout=setTimeout(()=>abort.abort(),Math.min(15000,remaining));
  active.add(abort);
  const event={phase:ctx.phase,method:method??(body===undefined?'GET':'POST'),
    path:new URL(config.endpoint+route).pathname,started:iso()};
  ctx.events.push(event);
  try {
    const response=await fetch(config.endpoint+route,{
      method:event.method,redirect:'manual',signal:abort.signal,
      headers:{'content-type':form?'application/x-www-form-urlencoded':'application/json',
        ...(token?{authorization:'Bearer '+token}:{})},
      body:body===undefined?undefined:form?new URLSearchParams(body):JSON.stringify(body)
    });
    let size=0;const buffers=[];
    if(response.body)for await(const chunk of response.body){
      size+=chunk.length;
      if(size>2*1024*1024){abort.abort();throw Error('Bounded HTTP response limit');}
      buffers.push(chunk);
    }
    const raw=Buffer.concat(buffers).toString('utf8');
    let value;try{value=JSON.parse(raw);}catch{value=raw;}
    event.status=response.status;event.bytes=size;
    return {status:response.status,headers:response.headers,value};
  } finally {clearTimeout(timeout);active.delete(abort);event.finished=iso();}
}
async function call(token,name,args={}) {
  ctx.lastTool=name;
  const r=await request('/mcp',{jsonrpc:'2.0',id:ctx.events.length+1,
    method:'tools/call',params:{name,arguments:args}},token);
  assert.equal(r.status,200,'MCP HTTP status for '+name);
  assert.ok(r.value.result,'MCP result for '+name);
  return r.value.result;
}
function value(result) {
  assert.equal(result.isError,false,'MCP tool must succeed');
  return JSON.parse(result.content[0].text);
}
async function concurrent(calls) {
  const settled=await Promise.allSettled(calls);
  const failed=settled.find(r=>r.status==='rejected');
  if(failed)throw failed.reason;
  return settled.map(r=>r.value);
}
async function grant(account,scope) {
  scope??=opts.app+'.read '+opts.app+'.write offline_access';
  const redirect='https://chatgpt.com/connector_platform_oauth_redirect';
  const clientName=opts.app+' production-rich '+ctx.runID;
  const registered=await request('/oauth/register',{redirect_uris:[redirect],client_name:clientName});
  assert.equal(registered.status,201,'DCR registration');
  const client={id:registered.value.client_id,name:clientName,redirect,
    returnedIssuedAt:registered.value.client_id_issued_at,observedMs:Date.now()};
  assert.equal(typeof client.id,'string');
  ctx.clients.push(client);await persist();
  const verifier=secret(randomBytes(36).toString('base64url'));
  const state=secret(randomBytes(20).toString('base64url'));
  const page=await request('/oauth/authorize?'+new URLSearchParams({
    client_id:client.id,redirect_uri:redirect,response_type:'code',
    code_challenge:createHash('sha256').update(verifier).digest('base64url'),
    code_challenge_method:'S256',scope,state,resource:config.endpoint+'/mcp',ui_locales:'he'
  }));
  assert.equal(page.status,200,'OAuth consent');
  assert.match(page.value,/dir="rtl"/,'Hebrew consent');
  const pending=page.value.match(/name="request" value="([^"]+)"/)?.[1];
  assert.ok(pending,'Original OAuth request field');
  ctx.pendingIDs.push(pending);await persist();
  const login=await request(opts.app==='gsd'?'/oauth/login':'/oauth/approve',
    {request:pending,...(opts.app==='lorvex'?{mode:'login'}:{}),
      email:account.email,password:account.password},null,{form:true});
  assert.equal(login.status,302,'Synthetic OAuth sign-in');
  const callback=new URL(login.headers.get('location'));
  assert.equal(callback.origin+callback.pathname,redirect,'Registered callback binding');
  assert.equal(callback.searchParams.get('state'),state,'OAuth state');
  assert.equal(callback.searchParams.get('iss'),config.endpoint,'Production issuer binding');
  const code=secret(callback.searchParams.get('code'));
  const fields={grant_type:'authorization_code',client_id:client.id,redirect_uri:redirect,
    code,code_verifier:verifier,resource:config.endpoint+'/mcp'};
  assert.equal((await request('/oauth/token',{...fields,code_verifier:'x'.repeat(48)},null,{form:true})).status,400,'PKCE mismatch');
  const token=await request('/oauth/token',fields,null,{form:true});
  assert.equal(token.status,200,'PKCE token');
  collectSecrets(token.value);
  const g={...token.value,client_id:client.id,accountId:account.id};
  ctx.grants.push(g);await persist();
  assert.equal((await request('/oauth/token',fields,null,{form:true})).status,400,'Code single use');
  return g;
}
async function registerAccounts() {
  for(let i=0;i<2;i++){
    const account={email:opts.app+'-prod-rich-'+ctx.runID.replaceAll('-','')+'-'+i+'@example.invalid',
      password:secret(randomBytes(28).toString('base64url')+'Az2!'),
      registrationAttempted:true,attemptedMs:Date.now(),id:null};
    ctx.accounts.push(account);await persist();
    const created=await request(opts.app==='gsd'?'/api/collections/users/records':'/v1/auth/register',
      {email:account.email,password:account.password,...(opts.app==='gsd'?{passwordConfirm:account.password}:{})});
    assert.ok((opts.app==='gsd'?[200,201]:[201]).includes(created.status),'Fresh synthetic signup');
    account.id=opts.app==='gsd'?created.value.id:created.value.user.id;
    assert.equal(typeof account.id,'string','Returned new account ID');
    account.registeredMs=Date.now();
    if(opts.app==='gsd'){
      await persist();
      const login=await request('/api/collections/users/auth-with-password',
        {identity:account.email,password:account.password});
      assert.equal(login.status,200,'Synthetic native login');
      assert.equal(login.value.record.id,account.id,'Native account binding');
      account.nativeToken=secret(login.value.token);
    }else{
      account.nativeToken=secret(created.value.access_token);
      account.nativeRefresh=secret(created.value.refresh_token);
    }
    await persist();
  }
}
function sourceFor(id,title='Execution details') {
  const prefix='doc_'+id.replaceAll('-','').toLowerCase(), field=prefix+'_field0';
  const fence=String.fromCharCode(96).repeat(3);
  return {field:'$'+field,source:'Synthetic production acceptance\n\n'+fence+'openui-lang renderTarget=swiftui\n'
    +'$'+field+' = ""\n'
    +'root = Stack([Card([TextContent('+JSON.stringify(title)+', "large-heavy"), '
    +'Form('+JSON.stringify(prefix)+', Buttons([]), [FormControl("Contact person", '
    +'Input('+JSON.stringify(field)+', "Contact person", "text", null, $'+field+'))])]), '
    +'Table([Col("Item", ["Documents"]), Col("Quantity", [1], "number")])])\n'+fence};
}
async function discovery() {
  const health=await request('/health');assert.equal(health.status,200);assert.equal(health.value.ok,true);
  const auth=await request('/.well-known/oauth-authorization-server');
  assert.equal(auth.status,200);assert.equal(auth.value.issuer,config.endpoint);
  const resource=await request('/.well-known/oauth-protected-resource');
  assert.equal(resource.status,200);assert.equal(resource.value.resource,config.endpoint+'/mcp');
  assert.deepEqual(resource.value.authorization_servers,[config.endpoint]);
  ctx.checks.actual_public_endpoint_and_issuer=true;
}
async function catalog(token) {
  const r=await request('/mcp',{jsonrpc:'2.0',id:2,method:'tools/list'},token);
  assert.equal(r.status,200);assert.equal(r.value.result.tools.length,config.toolCount);
  for(const name of ['set_rich_content','get_rich_content_catalog','get_task','create_task'])
    assert.ok(r.value.result.tools.some(t=>t.name===name),'Required deployed tool '+name);
  assert.ok(value(await call(token,'get_rich_content_catalog')).catalogs[0].componentNames.includes('Table'));
  ctx.checks.original_sdk_catalog_and_oauth=true;
}
async function tokenScopeChecks(a,account) {
  const ro=await grant(account,opts.app+'.read offline_access');
  const denied=await call(ro.access_token,'create_task',{title:'Must not be created',request_id:requestID('scope-denied')});
  assert.match(denied._meta['mcp/www_authenticate'][0],/insufficient_scope/);
  const oldRefresh=a.refresh_token;
  const refreshed=await request('/oauth/token',{grant_type:'refresh_token',client_id:a.client_id,
    refresh_token:oldRefresh,resource:config.endpoint+'/mcp'},null,{form:true});
  assert.equal(refreshed.status,200);collectSecrets(refreshed.value);
  Object.assign(a,refreshed.value);await persist();
  assert.equal((await request('/oauth/token',{grant_type:'refresh_token',client_id:a.client_id,
    refresh_token:oldRefresh,resource:config.endpoint+'/mcp'},null,{form:true})).status,400);
  ctx.checks.write_scope_and_refresh_rotation=true;
}

async function gsdScenario() {
  const [one,two]=ctx.accounts, a=await grant(one), b=await grant(two);
  await catalog(a.access_token);
  assert.equal(value(await call(a.access_token,'list_tasks')).total,0,'New account empty');
  const initialPlan=new Date(Math.floor(Date.parse(future(1))/1000)*1000+125).toISOString();
  const create={title:'GSD production rich '+ctx.runID,due_at:future(3),planned_at:initialPlan,request_id:requestID('create')};
  const pair=await concurrent([call(a.access_token,'create_task',create),call(a.access_token,'create_task',create)]);
  assert.deepEqual(pair[0],pair[1]);const task=value(pair[0]);ctx.entityIDs.push(task.taskId);await persist();
  assert.equal(value(await call(a.access_token,'list_tasks')).total,1);
  const foreign=value(await call(b.access_token,'create_task',{title:'Isolated other account',request_id:create.request_id}));
  ctx.entityIDs.push(foreign.taskId);await persist();
  assert.notEqual(foreign.taskId,task.taskId);
  assert.equal((await call(b.access_token,'get_task',{id:task.taskId})).isError,true);
  assert.equal((await call(b.access_token,'set_rich_content',{id:task.taskId,clear:true,request_id:requestID('foreign')})).isError,true);
  assert.equal(value(await call(b.access_token,'list_tasks')).total,1);
  ctx.checks.concurrent_replay_and_account_isolation=true;
  const fixture=sourceFor(ctx.runID);
  const richArgs={id:task.taskId,source:fixture.source,plain_text:'Documents and contact',request_id:requestID('rich-set')};
  const rich=value(await call(a.access_token,'set_rich_content',richArgs));
  assert.deepEqual(value(await call(a.access_token,'set_rich_content',richArgs)),rich);
  const before=value(await call(a.access_token,'get_task',{id:task.taskId})).task;
  const document=JSON.parse(before.rich_content);
  assert.equal(document.snapshot.identity.appID,'gsd');
  document.snapshot.values[fixture.field]='David Cohen';
  const raw=JSON.stringify(document);
  const clock=new Date(Math.max(Date.now(),Date.parse(before.client_updated_at))+1).toISOString();
  assert.equal((await request('/api/gsd/tasks/'+before.id,
    {expected_version:before.client_updated_at,data:{rich_content:raw,client_updated_at:clock}},
    one.nativeToken,{method:'PATCH'})).status,204);
  assert.equal(value(await call(a.access_token,'get_task',{id:task.taskId})).task.rich_content,raw);
  const edited=value(await call(a.access_token,'set_rich_content',{id:task.taskId,
    source:fixture.source+'\n\nUpdated passport',plain_text:'Passport and contact',
    request_id:requestID('rich-edit')}));
  const editedDoc=JSON.parse(edited.changes.rich_content);
  assert.equal(editedDoc.snapshot.values[fixture.field],'David Cohen');
  assert.ok(editedDoc.plainText.includes('David Cohen'));
  const summary=value(await call(a.access_token,'list_tasks',{query:'Passport'})).tasks[0];
  assert.equal(summary.has_rich_content,true);assert.equal(summary.rich_content,undefined);
  ctx.checks.real_mcp_author_native_state_sync_and_projection=true;
  const plannedBefore=value(await call(a.access_token,'get_task',{id:task.taskId})).task;
  assert.equal(Date.parse(plannedBefore.planned_date),Date.parse(initialPlan),'Created planning preserves milliseconds');
  assert.equal(Date.parse(plannedBefore.due_date),Date.parse(create.due_at),'Planning does not replace due date');
  const nextPlan=new Date(Math.floor(Date.parse(future(2))/1000)*1000+375).toISOString();
  const plannedUpdate={id:task.taskId,planned_at:nextPlan,request_id:requestID('plan-update')};
  const planReceipt=value(await call(a.access_token,'update_task',plannedUpdate));
  assert.deepEqual(value(await call(a.access_token,'update_task',plannedUpdate)),planReceipt,'Planning update replay');
  value(await call(a.access_token,'update_task',{id:task.taskId,title:create.title+' edited',request_id:requestID('plan-omit')}));
  const plannedOmitted=value(await call(a.access_token,'get_task',{id:task.taskId})).task;
  assert.equal(Date.parse(plannedOmitted.planned_date),Date.parse(nextPlan),'Omitted planning survives ordinary update');
  assert.equal(plannedOmitted.due_date,plannedBefore.due_date);
  assert.equal(plannedOmitted.rich_content,edited.changes.rich_content);
  for(const [label,args] of [
    ['civil',{planned_at:'2026-02-30T12:00:00.000Z'}],
    ['zero',{planned_at:'0001-01-01T00:00:00.000Z'}],
    ['set-clear',{planned_at:nextPlan,clear_planned:true}]
  ]){
    assert.equal((await call(a.access_token,'update_task',{id:task.taskId,...args,request_id:requestID('plan-invalid-'+label)})).isError,true,'Invalid planning rejected');
    assert.deepEqual(value(await call(a.access_token,'get_task',{id:task.taskId})).task,plannedOmitted,'Invalid planning does not mutate task');
  }
  assert.equal((await call(b.access_token,'update_task',{id:task.taskId,planned_at:nextPlan,request_id:requestID('foreign-plan')})).isError,true);
  assert.deepEqual(value(await call(a.access_token,'get_task',{id:task.taskId})).task,plannedOmitted);
  value(await call(a.access_token,'update_task',{id:task.taskId,clear_planned:true,request_id:requestID('plan-clear')}));
  const clearedPlan=value(await call(a.access_token,'get_task',{id:task.taskId})).task;
  assert.equal(clearedPlan.planned_date,'');assert.equal(clearedPlan.due_date,plannedBefore.due_date);
  assert.equal(clearedPlan.rich_content,edited.changes.rich_content);
  value(await call(a.access_token,'update_task',{id:task.taskId,planned_at:nextPlan,request_id:requestID('plan-restore')}));
  ctx.checks.canonical_planning_precision_omit_clear_replay_and_scope=true;

  value(await call(a.access_token,'set_completed',{id:task.taskId,completed:true,request_id:requestID('complete')}));
  assert.equal(value(await call(a.access_token,'get_task',{id:task.taskId})).task.completed,true);
  assert.equal(value(await call(a.access_token,'get_task',{id:task.taskId})).task.rich_content,edited.changes.rich_content);
  const del={id:task.taskId,request_id:requestID('trash-rich')};
  const removed=value(await call(a.access_token,'delete_task',del));
  assert.equal(removed.trashed,true);
  assert.deepEqual(value(await call(a.access_token,'delete_task',del)),removed,'Live replay without restart');
  const library=await request('/api/collections/gsd_library/records?perPage=100',undefined,one.nativeToken);
  assert.equal(library.status,200);
  const trash=library.value.items.find(r=>r.kind==='trash'&&JSON.parse(r.payload).id===task.taskId);
  assert.equal(JSON.parse(trash.payload).richContent,edited.changes.rich_content);
  assert.equal(JSON.parse(trash.payload).plannedDate,Date.parse(nextPlan),'Trash preserves exact planning');
  ctx.checks.canonical_complete_and_rich_trash_retention=true;
  for(const disposition of ['archive','trash']){
    const t=value(await call(a.access_token,'create_task',{title:'Explicit clear '+disposition,planned_at:initialPlan,request_id:requestID('clear-create-'+disposition)}));
    ctx.entityIDs.push(t.taskId);await persist();
    value(await call(a.access_token,'set_rich_content',{id:t.taskId,source:'Plain notes remain',plain_text:'Plain notes remain',
      request_id:requestID('clear-set-'+disposition)}));
    const clear=value(await call(a.access_token,'set_rich_content',{id:t.taskId,clear:true,request_id:requestID('clear-'+disposition)}));
    assert.equal(clear.changes.rich_content,'');
    value(await call(a.access_token,'update_task',{id:t.taskId,clear_planned:true,request_id:requestID('clear-plan-'+disposition)}));
    const current=value(await call(a.access_token,'get_task',{id:t.taskId})).task;
    assert.equal(current.rich_content,'');assert.equal(current.planned_date,'');
    assert.equal((await request('/api/gsd/tasks/'+current.id,{expected_version:current.client_updated_at,
      disposition,deleted_at:new Date(Math.max(Date.now(),Date.parse(current.client_updated_at))+1).toISOString()},
      one.nativeToken,{method:'DELETE'})).status,204,'Native framed DELETE '+disposition);
    const rows=await request('/api/collections/gsd_library/records?perPage=100',undefined,one.nativeToken);
    assert.equal(rows.status,200);
    const row=rows.value.items.find(r=>r.kind===disposition&&JSON.parse(r.payload).id===t.taskId);
    assert.ok(row);const payload=JSON.parse(row.payload);
    assert.equal(payload.richContent,'');assert.equal(payload.description,'Plain notes remain');assert.equal(payload.plannedDate,null,'Explicit planning clear survives '+disposition);
  }
  ctx.checks.explicit_clear_preserved_through_native_archive_and_trash=true;
  await tokenScopeChecks(a,one);
}

async function pull(account) {
  let cursor=0, all=[];
  for(let page=0;page<5;page++){
    const r=await request('/v1/sync/changes?cursor='+cursor+'&limit=200',undefined,account.nativeToken);
    assert.equal(r.status,200);assert.ok(Array.isArray(r.value.envelopes));
    all.push(...r.value.envelopes);
    if(!r.value.has_more)return all;
    assert.ok(r.value.cursor>cursor);cursor=r.value.cursor;
  }
  throw Error('Synthetic changes exceeded bounded pagination');
}
const latest=(rows,kind,id)=>{
  const found=rows.filter(e=>e.entity_type===kind&&e.entity_id===id).at(-1);
  assert.ok(found,'Native sync envelope readback');return found;
};
function nextClock(rows) {
  const newest=rows.map(e=>e.version).filter(v=>/^\d{13}_\d{4}_[0-9a-f]{16}$/.test(v)).sort().at(-1);
  let ms=Math.max(Date.now(),newest?Number(newest.slice(0,13)):0);
  let count=newest&&ms===Number(newest.slice(0,13))?Number(newest.slice(14,18))+1:0;
  if(count>=10000){ms++;count=0;}
  return String(ms).padStart(13,'0')+'_'+String(count).padStart(4,'0')+'_'+ctx.runID.replaceAll('-','').slice(0,16);
}
async function push(account,envelope,expected,label) {
  const r=await request('/v1/sync/push',{envelopes:[envelope],request_id:requestID(label),
    expected_versions:{[envelope.entity_type+':'+envelope.entity_id]:expected}},account.nativeToken);
  assert.equal(r.status,200,'Native conditional sync push '+label);
  assert.equal(r.value.results[0].status,'accepted','Exact native change accepted');
}
async function lorvexScenario() {
  const [one,two]=ctx.accounts, a=await grant(one), b=await grant(two);
  await catalog(a.access_token);
  assert.equal(value(await call(a.access_token,'list_tasks')).totalMatching,0);
  const create={title:'Lorvex production rich '+ctx.runID,due_date:future(3).slice(0,10),request_id:requestID('create')};
  const pair=await concurrent([call(a.access_token,'create_task',create),call(a.access_token,'create_task',create)]);
  assert.deepEqual(pair[0],pair[1]);const task=value(pair[0]).task;ctx.entityIDs.push(task.id);await persist();
  assert.equal(value(await call(a.access_token,'list_tasks')).totalMatching,1);
  const foreign=value(await call(b.access_token,'create_task',{title:'Isolated other account',request_id:create.request_id})).task;
  ctx.entityIDs.push(foreign.id);await persist();
  assert.notEqual(foreign.id,task.id);
  assert.equal((await call(b.access_token,'get_task',{id:task.id})).isError,true);
  assert.equal((await call(b.access_token,'set_rich_content',{id:task.id,clear:true,request_id:requestID('foreign')})).isError,true);
  const otherChanges=await pull(two);
  assert.ok(!otherChanges.some(e=>e.entity_id===task.id));
  ctx.checks.concurrent_replay_and_account_isolation=true;
  const fixture=sourceFor(ctx.runID);
  const richArgs={id:task.id,source:fixture.source,plain_text:'Documents and contact',request_id:requestID('rich-set')};
  const rich=value(await call(a.access_token,'set_rich_content',richArgs)).task;
  assert.equal(value(await call(a.access_token,'set_rich_content',richArgs)).task.rich_content,rich.rich_content);
  const document=JSON.parse(rich.rich_content);
  assert.equal(document.snapshot.identity.appID,'lorvex');
  assert.equal(document.snapshot.identity.messageID,task.id.toUpperCase());
  document.snapshot.values[fixture.field]='David Cohen';
  const raw=JSON.stringify(document);
  let rows=await pull(one), envelope=latest(rows,'task',task.id), clock=nextClock(rows);
  await push(one,{...envelope,version:clock,payload_schema_version:5,device_id:'synthetic-rich-'+ctx.runID,
    payload:JSON.stringify({...JSON.parse(envelope.payload),rich_content:raw,version:clock,content_version:clock})},
    envelope.version,'task-native-state');
  assert.equal(value(await call(a.access_token,'get_task',{id:task.id})).task.rich_content,raw);
  const edited=value(await call(a.access_token,'set_rich_content',{id:task.id,
    source:fixture.source+'\n\nUpdated passport',plain_text:'Passport and contact',
    request_id:requestID('rich-edit')})).task;
  assert.equal(JSON.parse(edited.rich_content).snapshot.values[fixture.field],'David Cohen');
  assert.ok(JSON.parse(edited.rich_content).plainText.includes('David Cohen'));
  const summary=value(await call(a.access_token,'search_tasks',{query:'Passport'})).tasks[0];
  assert.equal(summary.has_rich_content,true);assert.equal(summary.rich_content,undefined);
  ctx.checks.real_mcp_author_native_state_sync_and_projection=true;
  const reminderID=randomUUID(), reminderFixture=sourceFor(randomUUID(),'Reminder details');
  ctx.entityIDs.push(reminderID);await persist();
  rows=await pull(one);clock=nextClock(rows);
  const reminder={entity_type:'task_reminder',entity_id:reminderID,operation:'upsert',version:clock,
    device_id:'synthetic-rich-'+ctx.runID,payload_schema_version:5,
    payload:JSON.stringify({id:reminderID,task_id:task.id,created_at:iso(),reminder_at:future(1),version:clock})};
  await push(one,reminder,null,'reminder-create');
  const authored=value(await call(a.access_token,'set_rich_content',{id:task.id,reminder_id:reminderID,
    source:reminderFixture.source,plain_text:'Independent reminder contact',request_id:requestID('reminder-rich')})).task;
  assert.equal(authored.version,edited.version);assert.equal(authored.rich_content,edited.rich_content);
  let rem=authored.reminders.find(r=>r.id===reminderID), remDoc=JSON.parse(rem.rich_content);
  assert.equal(remDoc.snapshot.identity.conversationID,task.id.toUpperCase());
  assert.equal(remDoc.snapshot.identity.messageID,reminderID.toUpperCase());
  remDoc.snapshot.values[reminderFixture.field]='Main entrance';
  rows=await pull(one);envelope=latest(rows,'task_reminder',reminderID);clock=nextClock(rows);
  await push(one,{...envelope,version:clock,device_id:'synthetic-rich-'+ctx.runID,
    payload:JSON.stringify({...JSON.parse(envelope.payload),rich_content:JSON.stringify(remDoc),version:clock})},
    envelope.version,'reminder-native-state');
  const reminderEdited=value(await call(a.access_token,'set_rich_content',{id:task.id,reminder_id:reminderID,
    source:reminderFixture.source+'\n\nBring passport',plain_text:'Reminder passport',
    request_id:requestID('reminder-edit')})).task;
  rem=reminderEdited.reminders.find(r=>r.id===reminderID);
  assert.equal(JSON.parse(rem.rich_content).snapshot.values[reminderFixture.field],'Main entrance');
  assert.equal(reminderEdited.version,edited.version);assert.equal(reminderEdited.rich_content,edited.rich_content);
  assert.equal((await call(b.access_token,'set_rich_content',{id:task.id,reminder_id:reminderID,clear:true,
    request_id:requestID('foreign-reminder')})).isError,true);
  rows=await pull(one);envelope=latest(rows,'task_reminder',reminderID);clock=nextClock(rows);
  const retainedReminder=rem.rich_content, scheduled=JSON.parse(envelope.payload);
  await push(one,{...envelope,version:clock,device_id:'synthetic-rich-'+ctx.runID,
    payload:JSON.stringify({...scheduled,reminder_at:future(2),version:clock})},envelope.version,'reminder-reschedule');
  const rescheduled=value(await call(a.access_token,'get_task',{id:task.id})).task;
  rem=rescheduled.reminders.find(r=>r.id===reminderID);
  assert.equal(rem.reminder_at,future(2));assert.equal(rem.rich_content,retainedReminder);
  assert.equal(rescheduled.version,edited.version);assert.equal(rescheduled.rich_content,edited.rich_content);
  ctx.checks.independent_reminder_author_edit_state_and_reschedule=true;
  value(await call(a.access_token,'complete_task',{id:task.id,request_id:requestID('complete')}));
  assert.equal(value(await call(a.access_token,'get_task',{id:task.id})).task.status,'completed');
  value(await call(a.access_token,'reopen_task',{id:task.id,request_id:requestID('reopen')}));
  const reopened=value(await call(a.access_token,'get_task',{id:task.id})).task;
  assert.equal(reopened.status,'open');assert.equal(reopened.rich_content,edited.rich_content);
  assert.equal(reopened.reminders.find(r=>r.id===reminderID).rich_content,retainedReminder);
  ctx.checks.real_canonical_lifecycle_preserves_independent_documents=true;
  rows=await pull(one);envelope=latest(rows,'task_reminder',reminderID);clock=nextClock(rows);
  await push(one,{...envelope,operation:'delete',version:clock,device_id:'synthetic-rich-'+ctx.runID,
    payload:JSON.stringify({version:clock})},envelope.version,'reminder-cancel');
  const cancelled=value(await call(a.access_token,'get_task',{id:task.id})).task;
  assert.ok(!cancelled.reminders.some(r=>r.id===reminderID));
  assert.equal(cancelled.version,reopened.version);assert.equal(cancelled.rich_content,reopened.rich_content);
  assert.equal(latest(await pull(one),'task_reminder',reminderID).operation,'delete');
  ctx.checks.independent_reminder_cancel_tombstone_and_parent_preservation=true;
  const deletion={id:task.id,request_id:requestID('trash')};
  const removed=value(await call(a.access_token,'delete_task',deletion));
  assert.ok(removed.task.archived_at);
  assert.equal(removed.task.rich_content,edited.rich_content);
  assert.deepEqual(value(await call(a.access_token,'delete_task',deletion)),removed);
  assert.equal(value(await call(a.access_token,'list_tasks')).totalMatching,0);
  ctx.checks.canonical_trash_and_live_idempotent_replay=true;
  await tokenScopeChecks(a,one);
}

async function httpCleanup() {
  ctx.phase='http-cleanup';ctx.deadline=Date.now()+120000;
  const results=[];
  for(const g of ctx.grants){
    try {
      const r=await request('/oauth/revoke',{token:g.refresh_token??g.access_token,client_id:g.client_id},null,{form:true});
      results.push({kind:'oauth-revoke',clientId:g.client_id,status:r.status,passed:r.status===200});
    }catch(e){results.push({kind:'oauth-revoke',clientId:g.client_id,passed:false,error:scrub(e.message)});}
  }
  for(const account of ctx.accounts){
    if(opts.app==='gsd'){
      try {
        if(!account.nativeToken){
          const login=await request('/api/collections/users/auth-with-password',
            {identity:account.email,password:account.password});
          assert.equal(login.status,200,'Recover only this generated native login');
          if(account.id)assert.equal(login.value.record.id,account.id);
          account.id=login.value.record.id;account.nativeToken=secret(login.value.token);await persist();
        }
        const r=await request('/api/gsd/account',undefined,account.nativeToken,{method:'DELETE'});
        results.push({kind:'account-delete-http',accountId:account.id,email:account.email,status:r.status,passed:r.status===204});
      }catch(e){results.push({kind:'account-delete-http',accountId:account.id,email:account.email,passed:false,error:scrub(e.message)});}
    }else if(account.nativeToken){
      try {
        const r=await request('/v1/auth/logout',{},account.nativeToken);
        results.push({kind:'native-session-revoke',accountId:account.id,status:r.status,passed:r.status===200});
      }catch(e){results.push({kind:'native-session-revoke',accountId:account.id,passed:false,error:scrub(e.message)});}
    }
  }
  ctx.httpCleanup=results;ctx.httpSettled=active.size===0;await persist();return results;
}
function manifest() {
  return {schemaVersion:1,app:opts.app,runID:ctx.runID,endpoint:config.endpoint,
    sourceRevision:ctx.deployment.sourceRevision,clientBaseSourceRevision:config.clientBaseSourceRevision,
    sdkRevision:SDK,startedMs:ctx.startedMs,finishedMs:Date.now(),httpSettled:ctx.httpSettled===true,
    accounts:ctx.accounts.map(a=>({id:a.id,email:a.email,attemptedMs:a.attemptedMs,registeredMs:a.registeredMs??null})),
    clients:ctx.clients,pendingIDs:ctx.pendingIDs,entityIDs:ctx.entityIDs,
    exactScopeOnly:true,operatorCleanupRequired:true,httpCleanup:ctx.httpCleanup??[]};
}
async function loadJournal() {
  const st=await fs.stat(journalPath);assert.equal(st.mode&0o077,0,'Private recovery file permissions');
  ctx=JSON.parse(await fs.readFile(journalPath,'utf8'));collectSecrets(ctx);
  assert.equal(ctx.app,opts.app);assert.equal(ctx.endpoint,config.endpoint);
  assert.match(ctx.deployment.sourceRevision,/^[0-9a-f]{40}$/);
  assert.match(ctx.runID,/^[0-9a-f-]{36}$/);
  assert.ok(ctx.accounts.length<=2&&ctx.clients.length<=3);
  for(const [i,a] of ctx.accounts.entries())
    assert.equal(a.email,opts.app+'-prod-rich-'+ctx.runID.replaceAll('-','')+'-'+i+'@example.invalid');
}
function onSignal() {interrupted=true;for(const abort of active)abort.abort();}
process.on('SIGTERM',onSignal);process.on('SIGINT',onSignal);

if(opts.finalize){
  assert.ok(opts['operator-receipt'],'A successful separate operator cleanup receipt is required');
  await loadJournal();
  const http=JSON.parse(await fs.readFile(path.join(output,'http-acceptance.json'),'utf8'));
  const cleanupBytes=await fs.readFile(opts['operator-receipt']);
  const cleanup=JSON.parse(cleanupBytes);
  assert.equal(cleanup.app,opts.app);assert.equal(cleanup.runID,ctx.runID);
  assert.equal(cleanup.success,true);assert.equal(cleanup.executed,true);
  assert.equal(cleanup.fixtureManifestSHA256,SHA(await fs.readFile(path.join(output,'fixture-manifest.json'))));
  assert.ok(Object.values(cleanup.remaining).every(n=>n===0),'All fixture account/client/grant rows removed');
  assert.equal(SHA(await fs.readFile(ctx.deployment.receiptPath)),ctx.deployment.receiptSHA256,
    'Original activation witness must remain unchanged');
  ctx.phase='post-cleanup-verification';ctx.deadline=Date.now()+60000;ctx.events=[];
  const rejected=[];
  for(const a of ctx.accounts){
    const route=opts.app==='gsd'?'/api/collections/users/auth-refresh':'/v1/account/me';
    const r=await request(route,opts.app==='gsd'?{}:undefined,a.nativeToken);
    assert.ok([401,403,404].includes(r.status),'Deleted/revoked synthetic native identity rejected');
    rejected.push({accountId:a.id,status:r.status});
  }
  for(const g of ctx.grants){
    const r=await request('/mcp',{jsonrpc:'2.0',id:1,method:'tools/list'},g.access_token);
    assert.ok([401,403].includes(r.status),'Synthetic OAuth access rejected after cleanup');
  }
  assert.equal((await request('/health')).status,200,'Production health after cleanup');
  const passed=http.scenarioPassed===true&&http.httpCleanupPassed===true&&ctx.accounts.length===2;
  const receipt=await writeNew('production-acceptance-final.json',{
    passed,mode:'actual-production-endpoint',app:opts.app,endpoint:config.endpoint,
    sourceRevisionExpected:ctx.deployment.sourceRevision,clientBaseSourceRevision:config.clientBaseSourceRevision,
    activationWitness:ctx.deployment,sdkRevisionExpected:SDK,runID:ctx.runID,
    httpReceiptSHA256:SHA(await fs.readFile(path.join(output,'http-acceptance.json'))),
    operatorCleanupReceipt:{path:path.resolve(opts['operator-receipt']),sha256:SHA(cleanupBytes)},
    nativeIdentityRejections:rejected,postCleanupEvents:ctx.events,
    checks:http.checks,omittedSharedProductionChecks:plan.omittedSharedProductionChecks,
    accountDeletionMethod:opts.app==='gsd'?'authenticated HTTP204':'guarded exact-fixture SQLite transaction',
    completeFixtureCleanup:true,nativeUIClaim:false,testFlightClaim:false,finished:iso()
  });
  if(passed)await fs.unlink(journalPath);
  console.log(JSON.stringify({passed,receipt,privateRecoveryRemoved:passed}));
  process.exitCode=passed?0:1;
}else if(opts['http-cleanup-only']){
  await loadJournal();ctx.events=[];
  const results=await httpCleanup();
  try {await fs.access(path.join(output,'fixture-manifest.json'));}
  catch {await writeNew('fixture-manifest.json',manifest());}
  const receipt=await writeNew('http-cleanup-recovery-'+Date.now()+'.json',{
    app:opts.app,runID:ctx.runID,results,httpSettled:ctx.httpSettled,events:ctx.events,finished:iso()});
  console.log(JSON.stringify({receipt,passed:results.every(r=>r.passed),operatorCleanupStillRequired:true}));
  process.exitCode=results.every(r=>r.passed)?0:1;
}else{
  assert.ok(opts['activation-receipt'],'Root must provide the observed production activation witness');
  const activationPath=path.resolve(opts['activation-receipt']);
  const activationBytes=await fs.readFile(activationPath);
  assert.ok(activationBytes.length<=1024*1024,'Activation witness is bounded');
  const activation=JSON.parse(activationBytes);
  assert.equal(activation.app,opts.app);assert.equal(activation.endpoint,config.endpoint);
  assert.equal(activation.activated,true,'No test before actual deployment');
  assert.equal(activation.sdkRevision,SDK);
  assert.match(activation.sourceRevision,/^[0-9a-f]{40}$/);
  assert.match(activation.runtimeManifestSHA256,/^[0-9a-f]{64}$/);
  await fs.mkdir(output,{mode:0o700});
  ctx={schemaVersion:1,app:opts.app,endpoint:config.endpoint,runID:randomUUID(),startedMs:Date.now(),
    deployment:{sourceRevision:activation.sourceRevision,runtimeManifestSHA256:activation.runtimeManifestSHA256,
      receiptPath:activationPath,receiptSHA256:SHA(activationBytes)},
    phase:'scenario',deadline:Date.now()+480000,accounts:[],clients:[],pendingIDs:[],grants:[],entityIDs:[],events:[],checks:{}};
  await persist();let scenarioPassed=false,failure=null;
  try{
    await discovery();await registerAccounts();
    await (opts.app==='gsd'?gsdScenario():lorvexScenario());
    scenarioPassed=!interrupted;
  }catch(e){failure={name:e.name,code:e.code??null,message:scrub(e.message),lastTool:ctx.lastTool??null};}
  finally{
    await httpCleanup();
    const fixture=await writeNew('fixture-manifest.json',manifest());
    const httpCleanupPassed=ctx.httpCleanup.every(r=>r.passed)&&ctx.accounts.length===2&&ctx.accounts.every(a=>a.id);
    const receipt=await writeNew('http-acceptance.json',{
      passed:false,scenarioPassed,httpCleanupPassed:Boolean(httpCleanupPassed),operatorCleanupRequired:true,
      mode:'actual-production-endpoint',app:opts.app,...config,sdkRevisionExpected:SDK,runID:ctx.runID,
      deploymentSourceRevisionExpected:ctx.deployment.sourceRevision,activationWitness:ctx.deployment,
      started:new Date(ctx.startedMs).toISOString(),finished:iso(),checks:ctx.checks,events:ctx.events,
      cleanup:ctx.httpCleanup,failure,fixtureManifest:fixture,
      harnessSHA256:SHA(await fs.readFile(fileURLToPath(import.meta.url))),
      omittedSharedProductionChecks:plan.omittedSharedProductionChecks,
      cleanupClaim:opts.app==='gsd'?'HTTP204 accounts; exact OAuth/DCR/state cleanup pending':'SQL fixture cleanup pending; no HTTP204 claim'
    });
    console.log(JSON.stringify({scenarioPassed,httpCleanupPassed:Boolean(httpCleanupPassed),receipt,
      operatorCleanupRequired:true,failure}));
    process.exitCode=scenarioPassed&&httpCleanupPassed?0:1;
  }
}
