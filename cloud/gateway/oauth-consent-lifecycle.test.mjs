import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {createHash,randomBytes} from 'node:crypto';
import {createGateway} from './server.mjs';

const issuer='https://cloud.example/gsd-cloud';
const password='Synthetic consent passphrase';
async function fixture(t){
 const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-oauth-consent-'));
 const accounts=new Map([['existing@example.invalid',{id:'existing-user',password}]]);
 let now=Date.now(),pause=null,authCalls=0,created=0;
 const pb=http.createServer(async(req,res)=>{
  const buffers=[];for await(const chunk of req)buffers.push(chunk);
  const data=JSON.parse(Buffer.concat(buffers).toString()||'{}');
  if(req.url==='/api/collections/users/records'){
   if(accounts.has(data.email)){res.writeHead(400);return res.end('{}');}
   accounts.set(data.email,{id:'created-user-'+(++created),password:data.password});
   res.writeHead(201,{'content-type':'application/json'});
   return res.end(JSON.stringify({id:accounts.get(data.email).id}));
  }
  const account=accounts.get(data.identity);authCalls++;
  if(!account||account.password!==data.password){res.writeHead(401);return res.end('{}');}
  if(pause){const barrier=pause;barrier.count++;barrier.first();
   if(barrier.count===barrier.target)barrier.entered();await barrier.wait;}
  const token='h.'+Buffer.from(JSON.stringify({id:account.id,exp:9999999999})).toString('base64url')+'.s';
  res.writeHead(200,{'content-type':'application/json'});
  res.end(JSON.stringify({token,record:{id:account.id}}));
 });
 await new Promise(resolve=>pb.listen(0,'127.0.0.1',resolve));
 const app=createGateway({publicOrigin:issuer,pbOrigin:'http://127.0.0.1:'+pb.address().port,stateDir,clock:()=>now});
 await new Promise(resolve=>app.server.listen(0,'127.0.0.1',resolve));
 const origin='http://127.0.0.1:'+app.server.address().port;
 const request=async(route,body=null,form=false)=>{
  const response=await fetch(origin+route,{method:body===null?'GET':'POST',redirect:'manual',
   headers:body===null?{}:{'content-type':form?'application/x-www-form-urlencoded':'application/json',origin:new URL(issuer).origin},
   body:body===null?undefined:form?new URLSearchParams(body):JSON.stringify(body)});
  const text=await response.text();let value;try{value=JSON.parse(text);}catch{value=text;}
  return {status:response.status,value,headers:response.headers};
 };
 t.after(async()=>{pause?.release();app.server.closeAllConnections();await app.close();
  pb.closeAllConnections();await new Promise(resolve=>pb.close(resolve));
  await fs.rm(stateDir,{recursive:true,force:true});});
 const consent=async()=>{
  const redirect='https://chatgpt.com/connector_platform_oauth_redirect';
  const registered=await request('/oauth/register',{redirect_uris:[redirect],token_endpoint_auth_method:'none'});
  assert.equal(registered.status,201);
  const client=registered.value.client_id,verifier=randomBytes(48).toString('base64url');
  const page=await request('/oauth/authorize?'+new URLSearchParams({client_id:client,redirect_uri:redirect,
   response_type:'code',state:'consent-state',code_challenge:createHash('sha256').update(verifier).digest('base64url'),
   code_challenge_method:'S256',scope:'gsd.read',resource:issuer+'/mcp',ui_locales:'en'}));
  assert.equal(page.status,200);
  return {id:page.value.match(/name="request" value="([^"]+)"/)[1],client,verifier,redirect};
 };
 const login=(grant,create=false,secret=password)=>request(create?'/oauth/create-account':'/oauth/login',
  {request:grant.id,email:create?'created@example.invalid':grant.email||'existing@example.invalid',
   password:secret,...(create?{confirm:secret}:{})},true);
 const exchange=(grant,response)=>{
  const callback=new URL(response.headers.get('location'));
  assert.equal(callback.searchParams.get('state'),'consent-state');
  assert.equal(callback.searchParams.get('iss'),issuer);
  return request('/oauth/token',{grant_type:'authorization_code',client_id:grant.client,
   code:callback.searchParams.get('code'),code_verifier:grant.verifier,redirect_uri:grant.redirect,resource:issuer+'/mcp'},true);
 };
 const pauseAuth=(target=1)=>{
  let first,entered,release;
  const firstStarted=new Promise(resolve=>{first=resolve;}),started=new Promise(resolve=>{entered=resolve;});
  const wait=new Promise(resolve=>{release=resolve;});
  pause={target,count:0,first,entered,release,wait};
  return {firstStarted,started,release};
 };
 return {request,consent,login,exchange,pauseAuth,authCalls:()=>authCalls,
  advance:ms=>{now+=ms;},created:()=>created};
}

for(const create of [false,true]){
 const mode=create?'account creation':'login';
 test('one pending consent issues one code during concurrent '+mode,{timeout:5000},async t=>{
  const f=await fixture(t),grant=await f.consent(),barrier=f.pauseAuth(2);
  const first=f.login(grant,create);
  await barrier.firstStarted;
  const second=f.login({...grant,...(create?{email:'created@example.invalid'}:{})});
  await barrier.started;barrier.release();
  const results=await Promise.all([first,second]);
  assert.deepEqual(results.map(result=>result.status).sort(),[302,400]);
  const accepted=results.find(result=>result.status===302),token=await f.exchange(grant,accepted);
  assert.equal(token.status,200);assert.equal(token.value.scope,'gsd.read');
  assert.equal(token.value.refresh_token,undefined);
  assert.equal((await f.exchange(grant,accepted)).status,400);
  const calls=f.authCalls();
  assert.equal((await f.login(grant)).status,400);
  assert.equal(f.authCalls(),calls);
  if(create)assert.equal(f.created(),1);
 });

 test('consent expiry during PocketBase '+mode+' cannot mint a grant',{timeout:5000},async t=>{
  const f=await fixture(t),grant=await f.consent(),barrier=f.pauseAuth();
  const pending=f.login(grant,create);
  await barrier.started;
  f.advance(10*60000);barrier.release();
  const response=await pending;
  assert.equal(response.status,400);
  assert.equal(response.headers.get('location'),null);
  assert.match(response.value,/expired/i);
  const calls=f.authCalls();
  assert.equal((await f.login(grant)).status,400);
  assert.equal(f.authCalls(),calls);
  if(create)assert.equal(f.created(),1);
 });
}

test('failed password keeps the same consent available for an ordinary retry',{timeout:5000},async t=>{
 const f=await fixture(t),grant=await f.consent();
 const denied=await f.login(grant,false,'incorrect password');
 assert.equal(denied.status,200);assert.equal(denied.headers.get('location'),null);
 assert.match(denied.value,new RegExp('name="request" value="'+grant.id+'"'));
 const accepted=await f.login(grant);
 assert.equal(accepted.status,302);assert.equal((await f.exchange(grant,accepted)).status,200);
 assert.equal(f.authCalls(),2);
});
