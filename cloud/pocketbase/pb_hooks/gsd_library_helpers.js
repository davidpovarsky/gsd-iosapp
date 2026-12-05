function domainTask(row) {
  const stamp=v=>v&&Number.isFinite(Date.parse(v))?Date.parse(v):null;
  const out={id:row.task_id,title:row.title,description:row.description||'',
    urgent:!!row.urgent,important:!!row.important,completed:!!row.completed,
    createdAt:stamp(row.client_created_at)||0,updatedAt:stamp(row.client_updated_at)||0,
    recurrence:row.recurrence||'none',tags:row.tags||[],subtasks:row.subtasks||[],
    dependencies:row.dependencies||[],notificationEnabled:row.notification_enabled!==false,
    notificationSent:!!row.notification_sent,notifyBefore:row.notify_before||0,
    estimatedMinutes:row.estimated_minutes||0,timeSpent:row.time_spent||0,
    timeEntries:(row.time_entries||[]).map(t=>{
      const started=stamp(t.startedAt)||0;
      const result={id:t.id,startedAt:started};
      if(t.endedAt===undefined||t.endedAt===null)result.endedAt=started+(t.minutes||0)*60000;
      else if(t.endedAt)result.endedAt=stamp(t.endedAt);
      if(t.notes)result.notes=t.notes;
      return result;
    })};
  for(const [from,to] of [['completed_at','completedAt'],['due_date','dueDate'],
    ['saved_at','savedAt'],['last_notification_at','lastNotificationAt'],['snoozed_until','snoozedUntil']]){
    const value=stamp(row[from]);if(value!==null)out[to]=value;
  }
  // Empty is an explicit clear; an absent field remains unread for older clients.
  if(typeof row.rich_content==='string')out.richContent=row.rich_content;
  if(Object.prototype.hasOwnProperty.call(row,'planned_date'))
    out.plannedDate=plannedMillisFromWire(row.planned_date);
  if(row.focus_date&&row.focus_rank){out.focusDate=row.focus_date;out.focusRank=row.focus_rank;}
  return out;
}
function find(app, owner,kind,id) {
  try{return app.findFirstRecordByFilter("gsd_library","owner={:owner} && kind={:kind} && entity_id={:id}",{owner,kind,id});}
  catch(_){return null;}
}
function save(app,owner,kind,id,payload,version,deleted,expected) {
  let record=find(app,owner,kind,id);
  if(expected!==undefined && (record?record.getString("client_updated_at"):"")!==expected)
    throw new ApiError(412,"Library version conflict");
  if(record && record.getString("client_updated_at")===version &&
    (record.getString("payload")!==payload || record.getBool("deleted")!==!!deleted))
    throw new BadRequestError("Changed library data requires a new version");
  if(!record){record=new Record(app.findCollectionByNameOrId("gsd_library"));
    record.set("owner",owner);record.set("kind",kind);record.set("entity_id",id);}
  record.set("payload",payload);record.set("client_updated_at",version);record.set("deleted",!!deleted);
  app.save(record);
  return record;
}
function representableMillis(value) {
  if(typeof value!=='number'||!Number.isFinite(value))throw Error('Invalid planned date');
  const date=new Date(value);
  if(!Number.isFinite(date.getTime()))throw Error('Invalid planned date');
  const text=date.toISOString();
  if(text.length!==24||!/^\d{4}-/.test(text))throw Error('Invalid planned date');
  // PocketBase serializes Go's zero instant as an empty optional DateField.
  // Reject its encoded value before a write can lose the represented date.
  if(text==='0001-01-01T00:00:00.000Z')throw Error('Invalid planned date');
  return value;
}
function plannedMillisFromWire(value) {
  if(value===null||value==='')return null;
  if(typeof value!=='string')throw Error('Invalid planned date');
  const parts=/^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})$/.exec(value);
  if(!parts)throw Error('Invalid planned date');
  // Date.parse normalizes impossible days and 24:00; DateField's Go parser clears them.
  // Check civil components before parsing so invalid input never becomes a known clear.
  const year=Number(parts[1]),month=Number(parts[2]),day=Number(parts[3]);
  const leap=year%4===0&&(year%100!==0||year%400===0);
  const last=[31,leap?29:28,31,30,31,30,31,31,30,31,30,31][month-1];
  if(!last||day<1||day>last||Number(parts[4])>23||Number(parts[5])>59||Number(parts[6])>59)
    throw Error('Invalid planned date');
  return representableMillis(Date.parse(value.replace(' ','T')));
}
function domainPlanning(task) {
  if(!Object.prototype.hasOwnProperty.call(task,'plannedDate'))return {known:false};
  return {known:true,value:task.plannedDate===null?null:representableMillis(task.plannedDate)};
}
function libraryPlanning(app,owner,kind,id) {
  // An empty result means absence; actual query/decoding failures must abort the transaction.
  const rows=app.findRecordsByFilter('gsd_library',
    'owner={:owner} && kind={:kind} && entity_id={:id}','',1,0,{owner,kind,id});
  if(!rows.length||rows[0].getBool('deleted'))return {known:false};
  const task=JSON.parse(rows[0].getString('payload'));
  if(!task||task.id!==id)throw Error('Invalid recovery task identity');
  return domainPlanning(task);
}
function preserveLibraryPlanning(app,owner,kind,id,payload,active) {
  const task=JSON.parse(payload);
  if(domainPlanning(task).known)return payload;
  let planning={known:false};
  if(active&&active.collection().fields.getByName('planned_date'))
    planning={known:true,value:plannedMillisFromWire(active.getString('planned_date'))};
  if(!planning.known)planning=libraryPlanning(app,owner,kind,id);
  if(!planning.known)planning=libraryPlanning(app,owner,kind==='archive'?'trash':'archive',id);
  if(!planning.known)return payload;
  task.plannedDate=planning.value;
  return JSON.stringify(task);
}
function restorePlanning(app,owner,id,record) {
  // Match the original native recovery preference; known clear stops fallback too.
  let planning=libraryPlanning(app,owner,'trash',id);
  if(!planning.known)planning=libraryPlanning(app,owner,'archive',id);
  if(planning.known)record.set('planned_date',planning.value===null?'':new Date(planning.value).toISOString());
}
module.exports={domainTask,find,save,plannedMillisFromWire,domainPlanning,preserveLibraryPlanning,restorePlanning};
