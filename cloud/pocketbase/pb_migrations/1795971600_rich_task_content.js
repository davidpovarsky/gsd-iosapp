// The opaque versioned Hanlin document travels with the original task row.
// A missing patch field preserves it; an explicit empty string clears it.
migrate((app) => {
  const tasks = app.findCollectionByNameOrId('tasks');
  if (!tasks.fields.getByName('rich_content')) {
    tasks.fields.add(new TextField({name:'rich_content',max:1048576}));
    app.save(tasks);
  }
}, (_app) => { /* Rich user content remains intact on rollback. */ });
