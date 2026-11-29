import {createHash} from 'node:crypto';
import {createRichDocument, decodeRichDocument, encodeRichDocument, richDocumentCatalog as sdkCatalog, reidentifyRichDocument} from './hanlin-sdk/rich_document.mjs';

export function richDocumentCatalog() {
  return {...sdkCatalog(),hostActionIDs:['save_content','complete','reopen','mark_urgent','snooze_1h','start_timer','stop_timer'],
    actionScope:'Actions apply only to the displayed task, after a user gesture in the original Hanlin renderer.'};
}
export function plainTextFallback(value) {
  let fallback='';
  for (const {segment} of new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(value)) {
    if (fallback.length+segment.length>600) break;
    fallback+=segment;
  }
  return fallback;
}
export function taskRichSummary(row) {
  const {rich_content, richContent, ...summary} = row;
  return {...summary,has_rich_content:Boolean(rich_content || richContent)};
}
export function richContentPlainText(raw) {
  if (!raw) return '';
  try {
    const document=decodeRichDocument(raw);
    return document.snapshot.identity.appID==='gsd'?document.plainText:'';
  } catch { return ''; }
}
export function taskDocumentIdentity(taskID) {
  const digest = createHash('sha256').update('gsd.rich-content.task:' + taskID, 'utf8').digest().subarray(0,16);
  digest[6] = (digest[6] & 0x0f) | 0x80;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = digest.toString('hex').toUpperCase();
  return {appID:'gsd', conversationID:'5F4C6B45-6446-8A67-B150-1E134CCFBE0B',
    messageID:[hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-')};
}

export function richContentPatch(row, {source, plain_text, clear = false, reset_state = false}) {
  if (clear) {
    if (source !== undefined || plain_text !== undefined || reset_state) throw Error('Choose rich content or clear, not both');
    return {rich_content:''};
  }
  if (typeof source !== 'string' || typeof plain_text !== 'string') throw Error('source and plain_text are required');
  const identity = taskDocumentIdentity(row.task_id);
  const previousDocument = row.rich_content ? reidentifyRichDocument(row.rich_content, identity) : null;
  const document = createRichDocument({...identity, source, plainText:plain_text, previousDocument:reset_state?null:previousDocument});
  return {rich_content:encodeRichDocument(document), description:plainTextFallback(document.plainText)};
}

export function optionalRichContentPatch(row, args) {
  if (!('rich_source' in args) && !('rich_plain_text' in args) && args.clear_rich_content !== true && args.rich_reset_state !== true) return {};
  const patch=richContentPatch(row, {source:args.rich_source,plain_text:args.rich_plain_text,clear:args.clear_rich_content === true,reset_state:args.rich_reset_state === true});
  if (args.description !== undefined && patch.description !== undefined && args.description !== patch.description)
    throw Error('description must agree with the rich plain-text fallback');
  return patch;
}
