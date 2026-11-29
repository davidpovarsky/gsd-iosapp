import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {Readable} from 'node:stream';
import {createGateway} from './server.mjs';

test('native guarded DELETE preserves fixed and streamed bodies and the following account request', {timeout:10000}, async () => {
  const stateDir=await fs.mkdtemp(path.join(os.tmpdir(),'gsd-native-delete-proxy-'));
  const upstream=http.createServer(async(req,res)=>{
    const chunks=[];for await(const chunk of req)chunks.push(chunk);
    res.writeHead(200,{'content-type':'application/json'});
    res.end(JSON.stringify({method:req.method,path:req.url,body:Buffer.concat(chunks).toString('utf8'),
      authorization:req.headers.authorization,contentLength:req.headers['content-length'],
      transferEncoding:req.headers['transfer-encoding']}));
  });
  let gateway;
  try {
    await new Promise(resolve=>upstream.listen(0,'127.0.0.1',resolve));
    gateway=createGateway({publicOrigin:'https://fixture.invalid/gsd-cloud',
      pbOrigin:'http://127.0.0.1:'+upstream.address().port,stateDir});
    await new Promise(resolve=>gateway.server.listen(0,'127.0.0.1',resolve));
    const origin='http://127.0.0.1:'+gateway.server.address().port;
    const body=JSON.stringify({expected_version:'2026-11-29T20:00:00.000Z',disposition:'archive',note:'תוכן נשמר'});
    for(const streamed of [false,true]){
      const response=await fetch(origin+'/api/gsd/tasks/fixture12345678',{method:'DELETE',
        headers:{authorization:'fixture-native-session','content-type':'application/json'},
        body:streamed?Readable.from([body.slice(0,30),body.slice(30)]):body,
        ...(streamed?{duplex:'half'}:{}),signal:AbortSignal.timeout(4000)});
      assert.equal(response.status,200);
      const received=await response.json();
      assert.equal(received.body,body,'The guarded native delete body must reach PocketBase intact');
      assert.equal(received.authorization,'fixture-native-session');
      assert.equal(received.method,'DELETE');
      if(streamed)assert.equal(received.transferEncoding,'chunked');
      else assert.equal(received.contentLength,String(Buffer.byteLength(body)));
      const next=await fetch(origin+'/api/gsd/account',{method:'DELETE',
        headers:{authorization:'fixture-native-session'},signal:AbortSignal.timeout(4000)});
      assert.equal(next.status,200,'No leftover request bytes may poison the next account request');
      assert.equal((await next.json()).body,'');
    }
  } finally {
    if(gateway){gateway.server.closeAllConnections();await gateway.close();}
    upstream.closeAllConnections();await new Promise(resolve=>upstream.close(resolve));
    await fs.rm(stateDir,{recursive:true,force:true});
  }
});
