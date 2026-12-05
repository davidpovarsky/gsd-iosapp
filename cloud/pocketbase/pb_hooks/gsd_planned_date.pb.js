// Extend the original request chain without changing the dataset generation hook.
// Use its current transactional app; nested original PocketBase transactions share it.
onRecordCreateRequest((e)=>{
  const helper=require(__hooks+'/gsd_library_helpers.js');
  const body=e.requestInfo().body||{};
  const represented=Object.prototype.hasOwnProperty.call(body,'planned_date');
  if(represented){
    // RequestInfo already contains prepared DateTime objects at this hook.
    // Rebind this one raw field with the original decoder so invalid input cannot become a clear.
    const input=new DynamicModel({planned_date:''});
    try{e.bindBody(input);helper.plannedMillisFromWire(input.planned_date);}
    catch(_){throw new BadRequestError('Invalid planned date');}
    return e.next();
  }
  const owner=e.record.getString('owner');
  if(!e.auth||e.auth.collection().name!=='users'||e.auth.id!==owner)return e.next();
  const originalApp=e.app;
  originalApp.runInTransaction((tx)=>{
    helper.restorePlanning(tx,owner,e.record.getString('task_id'),e.record);
    e.app=tx;
    try{e.next();}finally{e.app=originalApp;}
  });
},'tasks');
