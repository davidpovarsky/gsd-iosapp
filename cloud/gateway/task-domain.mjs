import {createRequire} from 'node:module';
import {existsSync} from 'node:fs';
// Source checkouts and the original installed/backup layout share one validator.
const planningPath=existsSync(new URL('../pocketbase/pb_hooks/gsd_library_helpers.js',import.meta.url))
  ? '../pocketbase/pb_hooks/gsd_library_helpers.js' : '../pb_hooks/gsd_library_helpers.js';
const {plannedMillisFromWire}=createRequire(import.meta.url)(planningPath);

export function validPlannedDate(value) {
  if(typeof value!=='string'||!value||!/^\d{4}-\d{2}-\d{2}T/.test(value))
    throw Error('Use an ISO-8601 planning date with time and timezone');
  const millis=plannedMillisFromWire(value);
  if(millis===null)throw Error('Use clear_planned to remove the planning date');
  return new Date(millis).toISOString();
}

// Wire semantics shared with GSDModel's documented Task/Recurrence/TimeTracking contract.
export const quadrant = (urgent, important) => urgent
  ? (important ? 'urgentImportant' : 'urgentNotImportant')
  : (important ? 'notUrgentImportant' : 'notUrgentNotImportant');

// Explicit tag writes share TaskStore.canonicalTags semantics. Callers validate
// the array before entry; reads and unrelated edits retain remote tag bytes.
export function canonicalTaskTags(tags) {
  const seen=new Set(),canonical=[];
  for(const tag of tags) {
    const lower=[...tag].map(scalar=>scalar.toLowerCase()).join('');
    const key=lower.normalize('NFC');
    if(!seen.has(key)){seen.add(key);canonical.push(lower);}
  }
  return canonical;
}

export function validDate(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T/.test(value) || !Number.isFinite(Date.parse(value)))
    throw Error('Use an ISO-8601 date with time and timezone');
  return new Date(value).toISOString();
}
function advanceRecurringDate(value, recurrence) {
  let due = '';
  if (value && Number.isFinite(Date.parse(value))) {
    const d = new Date(value);
    if (recurrence === 'monthly') {
      const day = d.getUTCDate();
      d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() + 1);
      const last = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth()+1,0)).getUTCDate();
      d.setUTCDate(Math.min(day,last));
    } else d.setUTCDate(d.getUTCDate() + (recurrence === 'daily' ? 1 : 7));
    due=d.toISOString();
  }
  return due;
}
export function nextRecurringTask(row, now, newId) {
  if (!['daily','weekly','monthly'].includes(row.recurrence)) return null;
  const due=advanceRecurringDate(row.due_date,row.recurrence);
  const result = { ...row, task_id:newId(), completed:false, completed_at:'',
    due_date:due, client_created_at:now, client_updated_at:now, device_id:'chatgpt-cloud',
    notification_sent:false, last_notification_at:'', snoozed_until:'',
    time_spent:0,time_entries:[],saved_at:'',focus_date:'',focus_rank:0,
    subtasks:(row.subtasks||[]).map(s=>({id:newId(),title:s.title,completed:false})) };
  for(const k of ['id','collectionId','collectionName','created','updated','expand']) delete result[k];
  if(Object.prototype.hasOwnProperty.call(row,'planned_date')){
    if(row.planned_date===null||row.planned_date==='')result.planned_date='';
    else{
      if(typeof row.planned_date!=='string')throw Error('Invalid planned date');
      const planned=advanceRecurringDate(validDate(row.planned_date.replace(' ','T')),row.recurrence);
      if(planned.length!==24||!/^\d{4}-/.test(planned))throw Error('Invalid recurring planned date');
      result.planned_date=planned;
    }
  }
  return result;
}
export function dependencyWouldCycle(rows, id, dependency) {
  const graph=new Map(rows.map(r=>[r.task_id,r.dependencies||[]]));
  const seen=new Set(),stack=[dependency];
  while(stack.length) {
    const next=stack.pop();
    if(next===id)return true;
    if(seen.has(next))continue;
    seen.add(next);stack.push(...(graph.get(next)||[]));
  }
  return false;
}
export const builtInViews = [
 ['today-focus',"Today's Focus",'target'], ['this-week','This Week','calendar'],
 ['overdue','Overdue Backlog','exclamationmark.triangle'], ['no-deadline','No Deadline','calendar.badge.minus'],
 ['recently-added','Recently Added','sparkles'], ['weeks-wins',"This Week's Wins",'checkmark.seal'],
 ['all-completed','All Completed','checkmark.circle'], ['recurring','Recurring Tasks','repeat'],
 ['ready-to-work','Ready to Work','bolt']
].map(([id,name,icon])=>({id,name,icon,isBuiltIn:true}));
