import test from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {taskDocumentIdentity,richContentPatch,optionalRichContentPatch,plainTextFallback} from './rich-content.mjs';

const {domainTask} = createRequire(import.meta.url)('../pocketbase/pb_hooks/gsd_library_helpers.js');
test('archive and trash carry the exact rich content document', () => {
  const rich = '{"schemaVersion":1,"source":"שלום","snapshot":{"values":{"done":true}}}';
  const archived = domainTask({task_id:'rich-wire',title:'Task',rich_content:rich});
  assert.equal(archived.richContent,rich);
  assert.equal(JSON.parse(JSON.stringify(archived)).richContent,rich);
});
test('explicit clear survives archive and trash serialization distinctly from unread legacy content', () => {
  const fields = {task_id:'cleared-row',title:'Task',description:'Keep these plain notes',notification_enabled:true};
  const archived = JSON.parse(JSON.stringify(domainTask({...fields,rich_content:''})));
  assert.equal(archived.richContent,'');
  assert.equal(archived.description,fields.description);
  assert.equal(archived.notificationEnabled,true);
  const unread = JSON.parse(JSON.stringify(domainTask(fields)));
  assert.equal(Object.hasOwn(unread,'richContent'),false);
});
test('unknown rich document versions remain recoverable through the library', () => {
  const rich = '{"schemaVersion":99,"future":true}';
  assert.equal(domainTask({task_id:'rich-wire',title:'Task',rich_content:rich}).richContent,rich);
});
test('legacy tasks remain ordinary text without an invented document', () => {
  const legacy = domainTask({task_id:'legacy-row',title:'Task',description:'Existing notes'});
  assert.equal(legacy.description,'Existing notes');
  assert.equal(legacy.richContent,undefined);
});
test('server and native app bind a non-UUID task to the same rich document identity', () => {
  assert.equal(taskDocumentIdentity('rich-wire').messageID,'3B330014-CFE4-8CC6-B78C-CBB5A21F6850');
  const patch = richContentPatch({task_id:'rich-wire'}, {source:'Notes',plain_text:'Notes'});
  assert.deepEqual(JSON.parse(patch.rich_content).snapshot.identity,taskDocumentIdentity('rich-wire'));
  assert.equal(patch.description,'Notes');
});
test('unrelated updates preserve data, explicit clear works, and unknown documents cannot be silently replaced', () => {
  const row = {task_id:'rich-wire',rich_content:'{"schemaVersion":99}'};
  assert.deepEqual(optionalRichContentPatch(row,{title:'A change'}),{});
  assert.deepEqual(richContentPatch(row,{clear:true}),{rich_content:''});
  assert.throws(() => richContentPatch(row,{source:'Replacement',plain_text:'Replacement'}),/unsupported_schema_version/);
  assert.equal(row.rich_content,'{"schemaVersion":99}');
  assert.throws(() => richContentPatch(row,{clear:true,source:'Ambiguous'}));
});
test('interactive state survives authoring and recurring copies receive independent identities', () => {
  const first = richContentPatch({task_id:'rich-wire'},{source:'Notes',plain_text:'Notes'});
  const doc = JSON.parse(first.rich_content); doc.snapshot.values.packing = {done:true};
  const next = richContentPatch({task_id:'recurring-copy',rich_content:JSON.stringify(doc)},{source:'Next notes',plain_text:'Next'});
  const decoded = JSON.parse(next.rich_content);
  assert.deepEqual(decoded.snapshot.values,{packing:{done:true}});
  assert.deepEqual(decoded.snapshot.identity,taskDocumentIdentity('recurring-copy'));
  assert.equal(doc.snapshot.identity.messageID,taskDocumentIdentity('rich-wire').messageID);
  const reset=richContentPatch({task_id:'rich-wire',rich_content:JSON.stringify(doc)},{source:'Fresh values',plain_text:'Fresh',reset_state:true});
  assert.deepEqual(JSON.parse(reset.rich_content).snapshot.values,{});
  assert.throws(()=>richContentPatch({task_id:'rich-wire',rich_content:'{"schemaVersion":99}'},{source:'Fresh values',plain_text:'Fresh',reset_state:true}),/unsupported_schema_version/);
});
test('full plain text is retained while native-compatible notification fallback preserves whole characters', () => {
  const plain='a'.repeat(599)+'👨‍👩‍👧‍👦'+' Remaining summary';
  const patch=richContentPatch({task_id:'rich-wire'},{source:'Content',plain_text:plain});
  assert.equal(JSON.parse(patch.rich_content).plainText,plain);
  assert.equal(patch.description,'a'.repeat(599));
  assert.equal(plainTextFallback('a'.repeat(599)+'e\u0301'),'a'.repeat(599));
  assert.equal(optionalRichContentPatch({task_id:'rich-wire'},{rich_source:'Content',rich_plain_text:plain,description:patch.description}).description,patch.description);
  assert.throws(()=>optionalRichContentPatch({task_id:'rich-wire'},{rich_source:'Content',rich_plain_text:plain,description:'Conflicting notes'}),/must agree/);
});
