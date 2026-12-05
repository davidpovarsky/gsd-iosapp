// Canonical optional planning date. Omitted updates preserve it; empty/null clears it.
migrate((app)=>{
  const tasks=app.findCollectionByNameOrId('tasks');
  if(!tasks.fields.getByName('planned_date')){
    tasks.fields.add(new DateField({name:'planned_date'}));
    app.save(tasks);
  }
},(_app)=>{ /* Preserve user planning data on rollback. */ });
