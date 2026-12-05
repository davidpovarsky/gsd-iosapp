import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, mkdir, copyFile, rm, readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {pathToFileURL} from 'node:url';
import {validPlannedDate} from './task-domain.mjs';

test('installed and backup layout uses the same original planning validator bytes',async t=>{
  const root=await mkdtemp(join(tmpdir(),'gsd-planning-layout-'));
  t.after(()=>rm(root,{recursive:true,force:true}));
  await mkdir(join(root,'gateway'));await mkdir(join(root,'pb_hooks'));
  const domain=new URL('./task-domain.mjs',import.meta.url);
  const helper=new URL('../pocketbase/pb_hooks/gsd_library_helpers.js',import.meta.url);
  await copyFile(domain,join(root,'gateway/task-domain.mjs'));
  await copyFile(helper,join(root,'pb_hooks/gsd_library_helpers.js'));
  assert.deepEqual(await readFile(join(root,'pb_hooks/gsd_library_helpers.js')),await readFile(helper));
  const installed=await import(pathToFileURL(join(root,'gateway/task-domain.mjs')).href);
  for(const value of ['2026-12-06T10:15:30.125+02:00','0001-01-01T00:00:00.001Z'])
    assert.equal(installed.validPlannedDate(value),validPlannedDate(value));
  for(const value of ['0001-01-01T00:00:00.000Z','2026-02-30T12:00:00Z','2026-12-06T24:00:00Z','',null])
    assert.throws(()=>installed.validPlannedDate(value));
});
