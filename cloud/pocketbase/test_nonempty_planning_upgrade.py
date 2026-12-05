#!/usr/bin/env python3
"""Qualify the original planning migration on a populated, disposable PocketBase.
Only code from the recorded production source is replayed; no production data is read.
"""
import argparse, datetime, hashlib, importlib.util, json, os, pathlib, secrets
import signal, socket, sqlite3, subprocess, tempfile, time, urllib.request, urllib.error

def sha(value):
    return hashlib.sha256(value).hexdigest()

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--pocketbase", type=pathlib.Path, required=True)
    ap.add_argument("--evidence", type=pathlib.Path, required=True)
    ap.add_argument("--node", type=pathlib.Path, required=True)
    args=ap.parse_args()
    repo=pathlib.Path(__file__).resolve().parents[2]
    evidence=args.evidence.resolve()
    evidence.mkdir(mode=0o700, parents=True, exist_ok=False)
    fixture=evidence/"fixture"; fixture.mkdir(mode=0o700)
    for name in ("pb_data","pb_hooks","pb_migrations"):
        (fixture/name).mkdir(mode=0o700)
    candidate="0d0a1a055e5cd471606cccf94fc53d850aee8668"
    baseline="3056324348c5c568692f3786482f8f56544a1c3b"
    expected_old={
        "pb_hooks/gsd_library_helpers.js":"4b09c73abba0f64d5b1d092cf208ca35d3c91e8c431c7daae4e8c1f1b63295c9",
        "pb_hooks/gsd_guarded.pb.js":"df61b238bb3ebffdfe4107817396e5b0e95c085879d8dc792a2ff713ec6b637e",
        "pb_hooks/gsd_dataset.pb.js":"c1bc9e733936c26718e1ce55db9082b289cc751e8bb8a5fe8c494027936c4fd9",
        "pb_hooks/gsd_dataset_helpers.js":"38bd9558aaf002aaa65e926398040a4c90ad0eb234bcf0b06f76cd5ae7d23204",
        "pb_migrations/1795456800_initial_gsd.js":"34623df64de2f826c6bd03574300a8ae682d94363b249e7b62f34cc99f57bb03",
        "pb_migrations/1795467600_cloud_library.js":"8fa85d8c3929d71823640e0ec1bd4b512ba45e8e5f416b13f9777859c90888db",
        "pb_migrations/1795764000_dataset_generation.js":"6fc380d837a527702f99d99ee4ca3597cc48e00857904120b7f49da55364d6b3",
        "pb_migrations/1795971600_rich_task_content.js":"b9b4d93c32a6d019c2f9bd7da0023e5dec4cc9c83dc1bddccc9a6fb1baa6b9c2",
    }
    def blob(ref, rel):
        return subprocess.check_output(["git","-C",str(repo),"show",ref+":cloud/pocketbase/"+rel])
    candidate_inputs={}
    for folder in ("pb_hooks","pb_migrations"):
        for f in (repo/"cloud/pocketbase"/folder).glob("*.js"):
            rel=folder+"/"+f.name
            actual=f.read_bytes()
            assert actual==blob(candidate,rel), "Candidate product source differs"
            candidate_inputs[rel]=sha(actual)
    for rel,digest in expected_old.items():
        b=blob(baseline,rel)
        assert sha(b)==digest, "Baseline code is not exact observed production: "+rel
        (fixture/rel).write_bytes(b)
    (evidence/"source-inputs.json").write_text(json.dumps({
        "baseline":baseline,"candidate":candidate,"observedProductionRuntime":expected_old,
        "candidateRuntime":candidate_inputs,"binarySHA256":sha(args.pocketbase.read_bytes()),
        "binaryVersion":subprocess.check_output([str(args.pocketbase),"--version"],text=True).strip()
    },indent=2)+"\n")
    sock=socket.socket();sock.bind(("127.0.0.1",0));port=sock.getsockname()[1];sock.close()
    base="http://127.0.0.1:"+str(port)
    child=None;rawlog=None;phase=0;accounts=[];requests=[]
    receipt={"passed":False,"production":False,"syntheticOnly":True,"baseline":baseline,
             "candidate":candidate,"checks":[],"startedUTC":datetime.datetime.now(datetime.timezone.utc).isoformat()}
    def request(method,route,expected,body=None,account=None):
        headers={"Content-Type":"application/json","Accept":"application/json"}
        if account:headers["Authorization"]=account["token"]
        req=urllib.request.Request(base+route,data=None if body is None else json.dumps(body,ensure_ascii=False).encode(),
                                   headers=headers,method=method)
        try:
            with urllib.request.urlopen(req,timeout=8) as response:status=response.status;raw=response.read()
        except urllib.error.HTTPError as response:status=response.code;raw=response.read()
        requests.append({"method":method,"route":route.split("?")[0],"status":status})
        permitted=[expected] if isinstance(expected,int) else expected
        assert status in permitted, (method,route,status,raw.decode(errors="replace")[:700])
        return json.loads(raw) if raw else None
    def stop():
        nonlocal child,rawlog
        if child is None:return
        if child.poll() is None:
            os.killpg(child.pid,signal.SIGTERM)
            try:child.wait(timeout=12)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid,signal.SIGKILL);child.wait(timeout=5)
        rawlog.seek(0);text=rawlog.read().decode(errors="replace")
        safe="\n".join("[Local bootstrap credential omitted]" if "/pbinstall/" in line.lower() else line
                       for line in text.splitlines())
        (evidence/("pocketbase-phase"+str(phase)+".log")).write_text(safe+"\n")
        rawlog.close();child=None;rawlog=None
    def start():
        nonlocal child,rawlog,phase
        phase+=1;rawlog=tempfile.TemporaryFile()
        command=[str(args.pocketbase),"serve","--http=127.0.0.1:"+str(port),
                 "--dir="+str(fixture/"pb_data"),"--hooksDir="+str(fixture/"pb_hooks"),
                 "--migrationsDir="+str(fixture/"pb_migrations")]
        child=subprocess.Popen(command,cwd=fixture,stdout=rawlog,stderr=subprocess.STDOUT,start_new_session=True)
        deadline=time.monotonic()+12
        while time.monotonic()<deadline and child.poll() is None:
            try:
                with urllib.request.urlopen(base+"/api/health",timeout=.5) as response:
                    if response.status==200:return
            except (OSError,urllib.error.URLError):pass
            time.sleep(.05)
        raise RuntimeError("Original PocketBase failed its 12-second startup budget")
    tables=["users","tasks","gsd_library","gsd_dataset_state","gsd_dataset_resets"]
    def snapshot(columns=None):
        result={};column_map={}
        with sqlite3.connect("file:"+str(fixture/"pb_data/data.db")+"?mode=ro",uri=True) as db:
            assert db.execute("pragma integrity_check").fetchone()[0]=="ok"
            for table in tables:
                cols=columns[table] if columns else [x[1] for x in db.execute('pragma table_info("'+table+'")')]
                column_map[table]=cols
                quoted=",".join('"'+c.replace('"','""')+'"' for c in cols)
                rows=db.execute('select '+quoted+' from "'+table+'" order by id').fetchall()
                result[table]={"count":len(rows),"sha256":sha(json.dumps(rows,ensure_ascii=False,separators=(",",":")).encode())}
        return result,column_map
    def record(label):
        receipt["checks"].append(label)
    stamp="2026-12-05T12:00:00.000Z";step=0
    def nextstamp():
        nonlocal step
        step+=1
        return "2026-12-05T12:00:%02d.000Z"%step
    rich='{"version":1,"content":[{"type":"text","text":"שימור é 😀"}],"state":{"choice":"original"}}'
    wire={"title":"משימה קיימת é 😀","description":"line1\nשורה2","urgent":True,"important":False,
          "completed":False,"completed_at":"","client_created_at":stamp,"client_updated_at":stamp,
          "recurrence":"none","tags":["עברית","é","😀"],"subtasks":[{"id":"old-sub","title":"שלב","completed":False}],
          "dependencies":[],"notification_enabled":False,"notification_sent":True,"notify_before":10,
          "estimated_minutes":20,"time_spent":7,"time_entries":[{"id":"old-entry","startedAt":stamp,
              "endedAt":None,"minutes":7,"notes":"שימור\nnote"}],"due_date":"2026-12-10T18:00:00.375Z",
          "rich_content":rich,"device_id":"synthetic-upgrade"}
    def create(task_id,account,extra=None):
        return request("POST","/api/collections/tasks/records",[200,201],
                       dict(wire,owner=account["id"],task_id=task_id,**(extra or {})),account)
    def get(row,account):
        return request("GET","/api/collections/tasks/records/"+row["id"],200,account=account)
    def patch(row,account,data,expected=204):
        return request("PATCH","/api/gsd/tasks/"+row["id"],expected,
                       {"expected_version":row["client_updated_at"],"data":data},account)
    def library(task_id,kind,account):
        from urllib.parse import urlencode
        page=request("GET","/api/collections/gsd_library/records?"+urlencode({
            "filter":'entity_id="'+task_id+'" && kind="'+kind+'"',"perPage":20}),200,account=account)
        assert len(page["items"])==1
        return json.loads(page["items"][0]["payload"])
    try:
        start()
        for label in ("owner","foreign"):
            email="upgrade-"+label+"-"+secrets.token_hex(8)+"@example.invalid"
            password=secrets.token_urlsafe(24)+"Az2!"
            request("POST","/api/collections/users/records",[200,201],
                    {"email":email,"password":password,"passwordConfirm":password})
            auth=request("POST","/api/collections/users/auth-with-password",200,{"identity":email,"password":password})
            accounts.append({"id":auth["record"]["id"],"token":auth["token"]})
        owner,foreign=accounts
        row=create("canonical-live",owner)
        create("foreign-live",foreign)
        assert "planned_date" not in row
        for account in accounts:request("GET","/api/gsd/dataset",200,account=account)
        for kind in ("archive","trash","view"):
            payload={"id":"legacy-"+kind,"title":"שמור "+kind,"richContent":rich,"createdAt":0,"updatedAt":0}
            request("PUT","/api/gsd/library/"+kind+"/legacy-"+kind,204,
                    {"expected_version":"","client_updated_at":stamp,"payload":json.dumps(payload,ensure_ascii=False),
                     "deleted":False},owner)
        before,cols=snapshot();record("populated_original_production_schema")
        stop()
        spec=importlib.util.spec_from_file_location("original_backup",repo/"cloud/backup.py")
        backup=importlib.util.module_from_spec(spec);spec.loader.exec_module(backup)
        archived=backup.backup(fixture,evidence/"backups",10)
        assert backup.verify(archived)["tasks"]==2
        receipt["backupSHA256"]=sha(archived.read_bytes());record("original_nonempty_backup_restore")
        for rel in candidate_inputs:(fixture/rel).write_bytes(blob(candidate,rel))
        start()
        after,_=snapshot(cols)
        assert before==after, "Migration changed existing rows or opaque fields"
        with sqlite3.connect("file:"+str(fixture/"pb_data/data.db")+"?mode=ro",uri=True) as db:
            assert "planned_date" in [x[1] for x in db.execute("pragma table_info(tasks)")]
        receipt["preservedTables"]=before;record("all_original_rows_unchanged_during_upgrade")
        row=get(row,owner);assert row["planned_date"]==""
        assert row["time_entries"]==wire["time_entries"] and row["rich_content"]==rich
        record("legacy_missing_planning_and_rich_timer_preservation")
        plan="2026-12-12T09:15:00.125Z"
        patch(row,owner,{"planned_date":plan,"client_updated_at":nextstamp()})
        row=get(row,owner);assert row["planned_date"].replace(" ","T")==plan
        due=row["due_date"]
        patch(row,owner,{"title":"old-client update","client_updated_at":nextstamp()})
        row=get(row,owner);assert row["planned_date"].replace(" ","T")==plan and row["due_date"]==due
        record("planning_write_and_old_client_omission")
        for invalid in ("2026-02-30T12:00:00.000Z","0001-01-01T00:00:00.000Z"):
            patch(row,owner,{"planned_date":invalid,"client_updated_at":nextstamp()},400)
            assert get(row,owner)==row
        record("invalid_civil_and_zero_dates_rejected_without_mutation")
        patch(row,foreign,{"planned_date":plan,"client_updated_at":nextstamp()},[403,404])
        assert get(row,owner)==row
        record("foreign_account_refused")
        native=json.loads(subprocess.check_output([str(args.node),"-e",
            "const h=require(process.argv[1]);process.stdout.write(JSON.stringify(h.domainTask(JSON.parse(process.argv[2]))));",
            str(repo/"cloud/pocketbase/pb_hooks/gsd_library_helpers.js"),json.dumps(row,ensure_ascii=False)],text=True))
        native.pop("plannedDate")
        request("PUT","/api/gsd/library/archive/"+row["task_id"],204,
                {"expected_version":"","client_updated_at":nextstamp(),"payload":json.dumps(native,ensure_ascii=False),
                 "deleted":False},owner)
        payload=library(row["task_id"],"archive",owner)
        expected_ms=int(datetime.datetime.fromisoformat(plan.replace("Z","+00:00")).timestamp()*1000)
        assert payload["plannedDate"]==expected_ms and payload["richContent"]==rich
        restored=create(row["task_id"],owner,{"client_updated_at":nextstamp()})
        assert restored["task_id"]==row["task_id"] and restored["planned_date"].replace(" ","T")==plan
        record("old_client_archive_and_restore_preserve_canonical_planning")
        patch(restored,owner,{"planned_date":None,"client_updated_at":nextstamp()})
        restored=get(restored,owner);assert restored["planned_date"]==""
        request("DELETE","/api/gsd/tasks/"+restored["id"],204,
                {"expected_version":restored["client_updated_at"],"disposition":"trash","deleted_at":nextstamp()},owner)
        assert library(restored["task_id"],"trash",owner)["plannedDate"] is None
        restored=create(restored["task_id"],owner,{"client_updated_at":nextstamp()})
        assert restored["planned_date"]==""
        record("known_clear_in_trash_blocks_older_archive_planning")
        stable,stablecols=snapshot()
        stop();start()
        assert snapshot(stablecols)[0]==stable
        assert get(restored,owner)["planned_date"]==""
        record("restart_and_migration_reentry_preserve_complete_dataset")
        for account in accounts:request("DELETE","/api/collections/users/records/"+account["id"],204,account=account)
        assert all(value["count"]==0 for value in snapshot()[0].values())
        record("all_owned_fixture_rows_cleaned")
        receipt["passed"]=True
    except Exception as error:
        receipt["error"]=type(error).__name__+": "+str(error)
    finally:
        stop()
        receipt["sourceInputsUnchanged"]=all(sha((repo/"cloud/pocketbase"/name).read_bytes())==digest
                                            for name,digest in candidate_inputs.items())
        receipt["passed"]=receipt["passed"] and receipt["sourceInputsUnchanged"]
        receipt["requestCount"]=len(requests)
        receipt["finishedUTC"]=datetime.datetime.now(datetime.timezone.utc).isoformat()
        (evidence/"requests.json").write_text(json.dumps(requests,indent=2)+"\n")
        (evidence/"result.json").write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+"\n")
        print(json.dumps(receipt,ensure_ascii=False))
    return 0 if receipt["passed"] else 1
if __name__=="__main__":raise SystemExit(main())
