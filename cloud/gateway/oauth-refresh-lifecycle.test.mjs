import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {createHash,randomBytes} from 'node:crypto';
import {createGateway} from './server.mjs';

const issuer='https://cloud.example/gsd-cloud';
async function fixture(t) {
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-oauth-refresh-'));
  let pause=null,pbStatus=200,pbCalls=0,now=Date.now();
  const pbToken='h.'+Buffer.from(JSON.stringify({id:'fixture-user',exp:9999999999})).toString('base64url')+'.s';
  const pb=http.createServer(async(req,res)=>{
    for await(const chunk of req) {}
    pbCalls++;
    if(req.url==='/api/collections/users/auth-refresh'&&pause) {
      const pending=pause;pending.entered();
      await pending.wait;
    }
    res.writeHead(pbStatus,{'content-type':'application/json'});
    res.end(JSON.stringify({token:pbToken,record:{id:'fixture-user'},items:[]}));
  });
  await new Promise(r=>pb.listen(0,'127.0.0.1',r));
  const app=createGateway({publicOrigin:issuer,pbOrigin:'http://127.0.0.1:'+pb.address().port,stateDir,clock:()=>now});
  await new Promise(r=>app.server.listen(0,'127.0.0.1',r));
  const origin='http://127.0.0.1:'+app.server.address().port;
  const request=async(route,body=null,token=null,form=false)=>{
    const res=await fetch(origin+route,{method:body===null?'GET':'POST',redirect:'manual',
      headers:{...(body!==null?{'content-type':form?'application/x-www-form-urlencoded':'application/json'}:{}),
        ...(token?{authorization:'Bearer '+token}:{})},
      body:body===null?undefined:form?new URLSearchParams(body):JSON.stringify(body)});
    const text=await res.text();let value;try{value=JSON.parse(text);}catch{value=text;}
    return {status:res.status,headers:res.headers,value};
  };
  t.after(async()=>{
    pause?.release();app.server.closeAllConnections();await app.close();pb.closeAllConnections();
    await new Promise(r=>pb.close(r));await fs.rm(stateDir,{recursive:true,force:true});
  });
  const grant=async(scope='gsd.read gsd.write offline_access')=>{
    const redirect='https://chatgpt.com/connector_platform_oauth_redirect';
    const client=(await request('/oauth/register',{redirect_uris:[redirect],token_endpoint_auth_method:'none'})).value.client_id;
    const verifier=randomBytes(48).toString('base64url');
    const page=await request('/oauth/authorize?'+new URLSearchParams({
      client_id:client,redirect_uri:redirect,response_type:'code',state:'unchanged',
      code_challenge:createHash('sha256').update(verifier).digest('base64url'),
      code_challenge_method:'S256',scope,resource:issuer+'/mcp'
    }));
    const id=page.value.match(/name="request" value="([^"]+)"/)[1];
    const login=await request('/oauth/login',{request:id,email:'fixture@example.invalid',password:'fixture-password'},null,true);
    assert.equal(login.status,302);
    const code=new URL(login.headers.get('location')).searchParams.get('code');
    const result=await request('/oauth/token',{grant_type:'authorization_code',client_id:client,
      redirect_uri:redirect,code,code_verifier:verifier,resource:issuer+'/mcp'},null,true);
    assert.equal(result.status,200);
    return {...result.value,client};
  };
  const refresh=(grant,extra={})=>request('/oauth/token',{grant_type:'refresh_token',
    client_id:grant.client,refresh_token:grant.refresh_token,resource:issuer+'/mcp',...extra},null,true);
  const revoke=(grant,token)=>request('/oauth/revoke',{client_id:grant.client,token},null,true);
  const rpc=(method,params,token)=>request('/mcp',{jsonrpc:'2.0',id:1,method,params},token);
  const pauseRefresh=()=>{
    let entered,release;
    const started=new Promise(r=>{entered=r;});
    const wait=new Promise(r=>{release=r;});
    pause={entered,release,wait};
    return {started,release};
  };
  return {request,grant,refresh,revoke,rpc,pauseRefresh,pbCalls:()=>pbCalls,
    rejectAccount:()=>{pbStatus=401;},advance:milliseconds=>{now+=milliseconds;}};
}

for(const credential of ['access_token','refresh_token']) {
  test('Revoking '+credential+' during refresh prevents renewed access', {timeout:5000}, async t=>{
    const f=await fixture(t),g=await f.grant(),barrier=f.pauseRefresh();
    const pending=f.refresh(g);
    await barrier.started;
    assert.equal((await f.revoke(g,g[credential])).status,200);
    barrier.release();
    const result=await pending;
    assert.equal(result.status,400);
    assert.equal(result.value.error,'invalid_grant');
    assert.equal(result.value.access_token,undefined);
    const denied=await f.rpc('tools/list',{},g.access_token);
    assert.equal(denied.status,401);
    assert.equal((await f.refresh(g)).value.error,'invalid_grant');
  });
}

test('Concurrent refresh retains one winner and rejects the spent credential', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant(),barrier=f.pauseRefresh();
  const pending=f.refresh(g);
  await barrier.started;
  const second=await f.refresh(g);
  assert.equal(second.status,400);
  assert.equal(second.value.error,'invalid_grant');
  barrier.release();
  const first=await pending;
  assert.equal(first.status,200);
  assert.equal((await f.rpc('tools/list',{},first.value.access_token)).status,200);
  assert.equal((await f.refresh(g)).value.error,'invalid_grant');
});

test('Refresh narrows scopes and rejects widening without spending the valid refresh', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant();
  const narrowed=await f.refresh(g,{scope:'gsd.read offline_access'});
  assert.equal(narrowed.status,200);
  assert.equal(narrowed.value.scope,'gsd.read offline_access');
  const denied=await f.rpc('tools/call',{name:'create_task',arguments:{title:'Must not exist'}},narrowed.value.access_token);
  assert.equal(denied.value.result.isError,true);
  assert.match(denied.value.result._meta['mcp/www_authenticate'][0],/insufficient_scope/);
  const next={...narrowed.value,client:g.client},before=f.pbCalls();
  const widened=await f.refresh(next,{scope:'gsd.read gsd.write offline_access'});
  assert.equal(widened.status,400);
  assert.equal(widened.value.error,'invalid_scope');
  assert.equal(f.pbCalls(),before);
  const retained=await f.refresh(next);
  assert.equal(retained.status,200);
  assert.equal(retained.value.scope,'gsd.read offline_access');
});

test('Removing offline_access during refresh issues no replacement refresh token', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant();
  const narrowed=await f.refresh(g,{scope:'gsd.read'});
  assert.equal(narrowed.status,200);
  assert.equal(narrowed.value.scope,'gsd.read');
  assert.equal(narrowed.value.refresh_token,undefined);
  assert.equal((await f.refresh(g)).value.error,'invalid_grant');
});

test('Invalid refresh scopes leave the authorized credential usable', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant(),before=f.pbCalls();
  for(const scope of ['', 'unknown.scope', 'gsd.read unknown.scope']) {
    const invalid=await f.refresh(g,{scope});
    assert.equal(invalid.status,400);
    assert.equal(invalid.value.error,'invalid_scope');
  }
  assert.equal(f.pbCalls(),before);
  assert.equal((await f.refresh(g)).status,200);
});

test('Expiry while account refresh is pending does not extend the expired grant', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant(),barrier=f.pauseRefresh();
  const pending=f.refresh(g);
  await barrier.started;
  f.advance(31*24*3600*1000);
  barrier.release();
  const result=await pending;
  assert.equal(result.status,400);
  assert.equal(result.value.error,'invalid_grant');
});

test('Failed account refresh consumes the credential without issuing tokens', {timeout:5000}, async t=>{
  const f=await fixture(t),g=await f.grant();
  f.rejectAccount();
  assert.equal((await f.refresh(g)).value.error,'invalid_grant');
  const before=f.pbCalls();
  assert.equal((await f.refresh(g)).value.error,'invalid_grant');
  assert.equal(f.pbCalls(),before);
});
