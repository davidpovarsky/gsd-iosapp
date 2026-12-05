#!/usr/bin/env python3
"""Focused native Calendar execution over isolated source, products and devices."""
from __future__ import annotations
import argparse, hashlib, importlib, json, os, pathlib, plistlib, shutil, subprocess, sys, time, traceback
ROOT=pathlib.Path("/Users/m1/builds/gsd-calendar-next-a81ecac4")
SOURCE=ROOT/"source"
ORIGINAL=pathlib.Path("/Users/m1/builds/gsd-visual-dashboard-5ddbb-20261204/calendar-decoration-stage-a03c91e/controller")
SHA=subprocess.check_output(["git","-C",str(SOURCE),"rev-parse","HEAD"],text=True).strip()
BUILD="reconstructed-build-v1"
DATE_ROUTING=False
VERIFY_ORIGINAL_APP=True
APP_SHA="a03c91e6600d9b04a9185f1a843984e9583a742a"
STRICT="GSDCalendarPersistenceUITests/testCalendarCompletionControlDiagnosticUsesOriginalTask"
ROUTING="GSDCalendarInputRoutingUITests/testOriginalCalendarInputRoutingDiagnostic"
sys.dont_write_bytecode=True
sys.path[:0]=[str(ORIGINAL),str(SOURCE/"scripts")]
import calendar_completion_diagnostic_driver_v1 as prior
import gsd_local_supplemental_validation as native
import gsd_native_readonly_state_v1 as database
import gsd_calendar_completion_checkpoint_observer_v1 as completion

ENV=native.safe_environment(pathlib.Path("/Applications/Xcode.app/Contents/Developer"))
ENV["PYTHONDONTWRITEBYTECODE"]="1"
def dump(path,value): prior.append_json(path,value)
def command(argv,timeout=60):
    r=subprocess.run(list(map(str,argv)),env=ENV,text=True,capture_output=True,timeout=timeout)
    assert r.returncode==0, {"argv":argv,"code":r.returncode,"output":r.stdout[-3000:]+r.stderr[-3000:]}
    return r.stdout
def actual_source():
    assert prior.sha(SOURCE/"ScreenshotTests/GSDCalendarPersistenceUITests.swift")=="19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f"
    assert prior.sha(SOURCE/"ScreenshotTests/GSDCalendarInputRoutingUITests.swift")=="f7da67d25a951627e6309035bb52bde6e3c4e3fb287d95d30a3b73db88d7769f"
    return {"head":command(["git","-C",SOURCE,"rev-parse","HEAD"]).strip(),"strictTestSHA256":prior.sha(SOURCE/"ScreenshotTests/GSDCalendarPersistenceUITests.swift"),"appSource":APP_SHA,"runnerSource":SHA}
def products():
    build=json.loads((ROOT/BUILD/"build-result.json").read_text())
    assert build["success"]
    plan=json.loads(command(["mac-storage","plan","--workspace",SOURCE,"--project","GSD","--profile","visuals-ios27-simulator"]))
    dest=ROOT/BUILD/"Products"
    if not dest.exists():
        src=pathlib.Path(plan["derived"])/"Build/Products"
        before=prior.tree_manifest(src)
        command(["cp","-cR",src,dest],180)
        assert prior.tree_manifest(dest)==before
        dump(ROOT/BUILD/"products-manifest.json",before)
    else:
        assert prior.tree_manifest(dest)==json.loads((ROOT/BUILD/"products-manifest.json").read_text())
    if VERIFY_ORIGINAL_APP and BUILD!="reconstructed-build-v1":
        assert native.tree_digest(dest/"Debug-iphonesimulator/GSD.app")==native.tree_digest(ROOT/"reconstructed-build-v1/Products/Debug-iphonesimulator/GSD.app"), "Routing runner must use the unchanged reconstructed App"
    command(["codesign","--verify","--strict",dest/"Debug-iphonesimulator/GSD.app"])
    return dest
def test_config(evidence,product,method,device,variables):
    original=list(product.glob("*.xctestrun"))
    assert len(original)==1
    data=plistlib.loads(original[0].read_bytes())
    target=[t for c in data.get("TestConfigurations",[]) for t in c.get("TestTargets",[]) if t.get("BlueprintName")=="GSDScreenshotTests"]
    if not target: target=[v for k,v in data.items() if isinstance(v,dict) and (v.get("BlueprintName")=="GSDScreenshotTests" or k=="GSDScreenshotTests")]
    assert len(target)==1
    target=target[0]
    target["OnlyTestIdentifiers"]=[method]
    target.setdefault("EnvironmentVariables",{}).update(variables)
    output=evidence/"focused.xctestrun"
    output.write_bytes(plistlib.dumps(prior.replace_testroot(data,product)))
    argv=["xcodebuild","test-without-building","-xctestrun",str(output),"-destination","platform=iOS Simulator,id="+device,"-destination-timeout","90","-parallel-testing-enabled","NO","-collect-test-diagnostics","never","-resultBundlePath",str(evidence/"Calendar.xcresult"),"-testLanguage","en","-testRegion","US","-only-testing:GSDScreenshotTests/"+method]
    return argv
def shutdown(device):
    return prior.short_command(["xcrun","simctl","shutdown",device],environment=ENV,timeout=90)
def strict(name):
    evidence=ROOT/name
    evidence.mkdir()
    record={"kind":"unchanged_strict_calendar_on_recorded_product","started":time.time(),"source":actual_source(),"calendarAcceptanceEstablished":False}
    observer=None; manager=None
    try:
        product=products()
        record["productsManifestSHA256"]=prior.sha(ROOT/BUILD/"products-manifest.json")
        own=evidence/"owned-device";own.mkdir()
        manager=native.OwnedDevices(own,ENV)
        runtime=native.required_runtime(manager.before,"com.apple.CoreSimulator.SimRuntime.iOS-27-0","27.0","24A434")
        dtype=next(x for x in manager.before["devicetypes"] if x["identifier"]=="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro")
        device=manager.create(runtime,dtype,"Next-Calendar-Strict-a81ecac4","en")
        record["device"]=device;dump(evidence/"start.json",record)
        manager.boot_install(device,product/"Debug-iphonesimulator/GSD.app","en")
        artifacts=evidence/"native-artifacts";artifacts.mkdir()
        observer=completion.CalendarCompletionDatabaseObserver(source_sha=SHA,device=device,artifacts=artifacts,relative_observation="calendar-phone-en/calendar-persistence.json",evidence=evidence/"database-checkpoints",environment=ENV)
        observer.start()
        variables={"GSD_SYSTEM_SURFACE_FRESH_SIMULATOR":"1","GSD_SYSTEM_SURFACE_APP_SOURCE":SHA,"GSD_SYSTEM_SURFACE_SIMULATOR_UDID":device,"GSD_SYSTEM_SURFACE_ARTIFACTS":str(artifacts),"GSD_TEST_LANGUAGE":"en","GSD_CALENDAR_DEVICE_FAMILY":"phone"}
        argv=test_config(evidence,product,STRICT,device,variables)
        record["execution"]=prior.run_logged(argv,evidence/"test.log",environment=ENV,timeout=900)
        observer.close();record["observer"]=observer.summary()
        recfile=artifacts/"calendar-phone-en/calendar-persistence.json"
        if recfile.exists():record["nativeObservation"]=json.loads(recfile.read_text())
        if record["execution"]["returncode"]==0:
            record["databaseValidation"]=observer.validate()
            assert record["nativeObservation"]["passed"]
        record["strictPassed"]=record["execution"]["returncode"]==0
    except Exception:
        record["exception"]=traceback.format_exc()
    finally:
        if observer:observer.close()
        if manager:
            record["retainedDevices"]={d:shutdown(d) for d in manager.devices}
        record["finished"]=time.time()
        dump(evidence/"result.json",record)
        print(json.dumps({"evidence":str(evidence),"strictPassed":record.get("strictPassed"),"device":record.get("device"),"exception":record.get("exception"),"nativeFailure":record.get("nativeObservation",{}).get("failure")}),flush=True)


def routing(name):
    import threading, uuid, signal
    evidence=ROOT/name;evidence.mkdir()
    baseline=json.loads((ROOT/"strict-reconstruction-v2/result.json").read_text())
    assert baseline.get("strictPassed") is False, baseline.get("exception")
    origin=baseline["device"]
    task=baseline["nativeObservation"]["tasks"][0]
    assert len(baseline["nativeObservation"]["tasks"])==1
    if DATE_ROUTING:
        matches=list((pathlib.Path("/Users/m1/Library/Developer/CoreSimulator/Devices")/origin/"data/Containers/Shared/AppGroup").glob("*/gsd.sqlite"))
        assert len(matches)==1
        origin_db=matches[0]
        old_snapshot=None
    else:
        old_snapshot=json.loads((ROOT/"strict-reconstruction-v2/database-checkpoints/completion-baseline.logical-database.json").read_text())
        origin_db=pathlib.Path(old_snapshot["databasePath"])
    def raw_files():
        return {str(p):{"sha256":prior.sha(p),"bytes":p.stat().st_size} for p in [origin_db,origin_db.with_name("gsd.sqlite-wal"),origin_db.with_name("gsd.sqlite-shm")] if p.exists()}
    record={"kind":"reconstructed_original_calendar_input_routing","source":actual_source(),"origin":origin,"task":task,"started":time.time(),"oldStateContinuity":"Original Friday device/products unavailable; fresh original strict fixture retained unchanged.","originRawBefore":raw_files(),"calendarAcceptanceEstablished":False}
    device=None;stop=threading.Event();errors=[];snapshots=[];records=[];worker=None
    try:
        product=products()
        inventory=json.loads(command(["xcrun","simctl","list","devices","--json"]))
        before={x["udid"]:x for v in inventory["devices"].values() for x in v}
        assert before[origin]["state"]=="Shutdown"
        reuse=os.environ.get("GSD_ROUTING_REUSE_OWNED_RECORD")
        if reuse:
            owned=pathlib.Path(reuse).resolve()
            assert owned.is_relative_to(ROOT) and owned.name=="owned-clone.json"
            previous=json.loads(owned.read_text())
            device=previous["device"]
            assert previous["origin"]==origin and device!=origin and previous["task"]==task
            assert device in before and before[device]["name"].startswith("GSD-Calendar-Routing-a81ecac4-")
            clone={"returncode":0,"reusedOwnedRecord":str(owned),"recordSHA256":prior.sha(owned)}
            found=[before[device]]
        else:
            name="GSD-Calendar-Routing-a81ecac4-"+uuid.uuid4().hex[:8]
            clone=prior.short_command(["xcrun","simctl","clone",origin,name],environment=ENV,timeout=90)
            new_inventory=json.loads(command(["xcrun","simctl","list","devices","--json"]))
            found=[x for v in new_inventory["devices"].values() for x in v if x["name"]==name and x["udid"] not in before]
            assert len(found)==1,clone
            device=found[0]["udid"]
        record.update(device=device,cloneCommand=clone);dump(evidence/"owned-clone.json",record)
        assert clone["returncode"]==0 and found[0]["state"] in ["Shutdown","Booted"]
        assert record["originRawBefore"]==raw_files()
        if found[0]["state"]=="Shutdown":command(["xcrun","simctl","boot",device])
        command(["xcrun","simctl","bootstatus",device,"-b"],300)
        installed=pathlib.Path(command(["xcrun","simctl","get_app_container",device,"com.itorah.gsd","app"]).strip())
        assert native.tree_digest(installed)==native.tree_digest(ROOT/"reconstructed-build-v1/Products/Debug-iphonesimulator/GSD.app")
        group=database.owned_group_container(device,"com.itorah.gsd",ENV)
        cloned_before=database.logical_database_state(group/"gsd.sqlite",group)
        if old_snapshot is not None: assert cloned_before["logicalSHA256"]==old_snapshot["logicalSHA256"]
        else:
            tasks=database.decoded_rows(cloned_before,"tasks")
            assert len(tasks)==1 and tasks[0]["id"]==task["id"] and tasks[0]["title"]==task["title"] and tasks[0]["dueDate"] is None and tasks[0]["completed"]==0
        dump(evidence/"clone-baseline.json",cloned_before)
        artifacts=evidence/"native-artifacts";artifacts.mkdir()
        child=artifacts/"calendar-routing-phone-en"
        def snap(phase):
            result=database.logical_database_state(group/"gsd.sqlite",group)
            dump(evidence/(phase+".logical-database.json"),result)
            return result
        def debugger(request):
            current_app=pathlib.Path(command(["xcrun","simctl","get_app_container",device,"com.itorah.gsd","app"]).strip())
            assert device in str(current_app)
            assert native.tree_digest(current_app)==native.tree_digest(ROOT/"reconstructed-build-v1/Products/Debug-iphonesimulator/GSD.app")
            executable=str(current_app/"GSD")
            entries=command(["ps","-axo","pid=,comm="]).splitlines()
            matches=[int(line.strip().split(None,1)[0]) for line in entries if line.strip().split(None,1)[-1]==executable]
            assert len(matches)==1,{"matchingAppPIDs":matches}
            pid=matches[0]
            controls=request["controls"]
            assert controls["appForeground"] is True
            points=[]
            for c in controls["controls"]:
                assert c["globalCount"]==c["scopedCount"]==1
                f=c["global"][0]["frame"]
                points.append({"role":c["role"],"x":f["x"]+f["width"]/2,"y":f["y"]+f["height"]/2})
            params={"pid":pid,"executable":executable,"points":points,"result":str(evidence/"lldb-result.json")}
            dump(evidence/"lldb-input.json",params)
            debug_script=evidence/"bounded_uikit_hit_test.py"
            code=LLDB_SCRIPT.replace("__INPUT_JSON__",repr(json.dumps(params)))
            debug_script.write_text(code)
            lldb=command(["xcrun","--find","lldb"]).strip()
            argv=[lldb,"--no-lldbinit","--batch","--attach-pid",str(pid),"-o","command script import "+str(debug_script),"-o","quit"]
            result={"argv":argv,"pid":pid,"attempted":True}
            proc=subprocess.Popen(argv,env=ENV,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,start_new_session=True)
            try:
                output,_=proc.communicate(timeout=40)
                result["returncode"]=proc.returncode
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid,signal.SIGTERM)
                try:output,_=proc.communicate(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid,signal.SIGKILL);output,_=proc.communicate(timeout=5)
                result["timedOut"]=True
            (evidence/"lldb.log").write_text(output)
            result["logSHA256"]=prior.sha(evidence/"lldb.log")
            lldb_result_path=evidence/"lldb-result.json"
            detail=json.loads(lldb_result_path.read_text()) if lldb_result_path.exists() else {}
            result["detail"]=detail
            stat=command(["ps","-p",str(pid),"-o","stat="]).strip()
            result["appProcessStateAfter"]=stat
            result["detached"]=detail.get("detached") is True or (not detail and "T" not in stat)
            result["resumed"]="T" not in stat and result["detached"]
            result["routingOutcome"]="opaque"
            result["physicalProbeAuthorized"]=result["resumed"] and not DATE_ROUTING
            dump(evidence/"debugger-observation.json",result)
            assert result["detached"] and result["resumed"],result
            return result
        def observe():
            try:
                for phase in ["routing-ready","routing-before-probe","routing-final"]:
                    request_path=child/("routing-"+phase+".request.json")
                    while not stop.wait(.15):
                        if request_path.exists():break
                    if stop.is_set():return
                    request=json.loads(request_path.read_text())
                    assert request["phase"]==phase and request["simulator"]==device and request["taskIDs"]==[task["id"]]
                    assert request["appSourceSHA"]==APP_SHA and request["runnerSourceSHA"]==SHA and request["cloneOrigin"]==origin
                    state=snap(phase)
                    ack={k:request[k] for k in ["schemaVersion","phase","nonce","appSourceSHA","runnerSourceSHA","simulator","cloneOrigin","taskIDs"]}
                    ack.update(verified=True,sqlWrites=0)
                    if phase=="routing-ready":
                        assert state["logicalSHA256"]==cloned_before["logicalSHA256"]
                        debug=debugger(request)
                        ack.update(debuggerAttempted=True,debuggerDetached=debug["detached"],ownedAppResumed=debug["resumed"],routingOutcome=debug["routingOutcome"],physicalProbeAuthorized=debug["physicalProbeAuthorized"])
                    elif phase=="routing-before-probe":
                        assert state["logicalSHA256"]==cloned_before["logicalSHA256"],"Read-only debugger changed canonical state"
                        ack["canonicalStateUnchanged"]=True
                    else:
                        if state["logicalSHA256"]==cloned_before["logicalSHA256"]:
                            ack["canonicalOutcome"]="unchanged"
                        else:
                            base_req={"diagnosticOnly":True,"taskIDs":[task["id"]],"tasks":[task]}
                            completion.validate_transition("completion-completed",base_req,state,[cloned_before])
                            previous=completion.queue_for(cloned_before,task["id"])
                            current=completion.queue_for(state,task["id"])
                            assert len(set(current)-set(previous))==1,"One physical completion must enqueue exactly one update"
                            ack["canonicalOutcome"]="canonical_completion"
                    dump(child/("routing-"+phase+".ack.json"),ack)
                    records.append(ack);snapshots.append(state)
            except Exception:
                errors.append(traceback.format_exc())
                dump(evidence/"observer-error.json",{"errors":errors})
        worker=threading.Thread(target=observe,daemon=True);worker.start()
        variables={"GSD_INPUT_ROUTING_OWNED_CLONE":"1","GSD_INPUT_ROUTING_APP_SOURCE":APP_SHA,"GSD_INPUT_ROUTING_RUNNER_SOURCE":SHA,"GSD_INPUT_ROUTING_SIMULATOR_UDID":device,"GSD_INPUT_ROUTING_CLONE_ORIGIN":origin,"GSD_INPUT_ROUTING_TASK_ID":task["id"],"GSD_INPUT_ROUTING_TASK_TITLE":task["title"],"GSD_INPUT_ROUTING_ARTIFACTS":str(artifacts),"GSD_INPUT_ROUTING_ALLOW_ONE_PROBE":"1"}
        method="GSDCalendarInputRoutingUITests/testOriginalDateSwitchInputRoutingDiagnostic" if DATE_ROUTING else ROUTING
        argv=test_config(evidence,product,method,device,variables)
        record["execution"]=prior.run_logged(argv,evidence/"test.log",environment=ENV,timeout=600)
        stop.set();worker.join(45)
        record["observerRecords"]=records;record["observerErrors"]=errors
        receipt=child/"calendar-input-routing.json"
        if receipt.exists():record["nativeObservation"]=json.loads(receipt.read_text())
        record["collectionComplete"]=record["execution"]["returncode"]==0 and not errors and len(records)==3
    except Exception:
        record["exception"]=traceback.format_exc()
    finally:
        stop.set()
        if worker:worker.join(45)
        if device:record["shutdown"]=shutdown(device)
        record["originRawAfter"]=raw_files()
        record["originRawUnchanged"]=record["originRawBefore"]==record["originRawAfter"]
        record["finished"]=time.time()
        dump(evidence/"result.json",record)
        print(json.dumps({"evidence":str(evidence),"collectionComplete":record.get("collectionComplete"),"device":device,"exception":record.get("exception"),"observerErrors":errors,"nativeFailure":record.get("nativeObservation",{}).get("failure"),"canonicalOutcome":record.get("nativeObservation",{}).get("canonicalOutcome")}),flush=True)

LLDB_SCRIPT=r'''import json,lldb,traceback
data=json.loads(__INPUT_JSON__)
def __lldb_init_module(debugger, internal_dict):
    process=debugger.GetSelectedTarget().GetProcess()
    record={"pid":process.GetProcessID(),"attached":process.IsValid()}
    try:
        assert process.GetProcessID()==data["pid"]
        threads=[process.GetThreadAtIndex(i) for i in range(process.GetNumThreads())]
        candidates=[t for t in threads if t.GetQueueName()=="com.apple.main-thread"]
        assert len(candidates)==1,[(t.GetIndexID(),t.GetQueueName()) for t in threads]
        thread=candidates[0];process.SetSelectedThread(thread)
        record["mainThread"]={"id":thread.GetThreadID(),"queue":thread.GetQueueName()}
        options=lldb.SBExpressionOptions()
        options.SetLanguage(lldb.eLanguageTypeObjC)
        options.SetTimeoutInMicroSeconds(5000000)
        options.SetUnwindOnError(True);options.SetIgnoreBreakpoints(True);options.SetTryAllThreads(False);options.SetStopOthers(True)
        frame=thread.GetFrameAtIndex(0)
        imported=frame.EvaluateExpression("@import UIKit;",options)
        record["importError"]=str(imported.GetError())
        points="@["+",".join('@{@"role":@"'+p["role"]+'",@"x":@('+str(p["x"])+'),@"y":@('+str(p["y"])+')}' for p in data["points"])+"]"
        expr='''+"'"+r'''({ NSMutableArray *output=[NSMutableArray array]; NSArray *points=POINTS; NSUInteger windowIndex=0; for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) { if (![scene isKindOfClass:[UIWindowScene class]] || scene.activationState != UISceneActivationStateForegroundActive) continue; for (UIWindow *window in ((UIWindowScene *)scene).windows) { if (windowIndex++ >= 8) break; NSMutableArray *hits=[NSMutableArray array]; for (NSDictionary *point in points) { CGPoint screenPoint=CGPointMake([(NSNumber *)point[@"x"] doubleValue],[(NSNumber *)point[@"y"] doubleValue]); CGPoint local=[window convertPoint:screenPoint fromCoordinateSpace:window.windowScene.screen.coordinateSpace]; UIView *hit=[window hitTest:local withEvent:nil]; NSMutableArray *ancestors=[NSMutableArray array]; UIView *view=hit; for (NSUInteger depth=0; view && depth<12; depth++,view=view.superview) { [ancestors addObject:@{@"class":NSStringFromClass([view class]),@"frame":NSStringFromCGRect(view.frame),@"bounds":NSStringFromCGRect(view.bounds),@"hidden":@(view.hidden),@"alpha":@(view.alpha),@"userInteractionEnabled":@(view.userInteractionEnabled)}]; } [hits addObject:@{@"role":point[@"role"],@"screenX":point[@"x"],@"screenY":point[@"y"],@"localPoint":NSStringFromCGPoint(local),@"ancestors":ancestors}]; } [output addObject:@{@"window":NSStringFromClass([window class]),@"key":@(window.isKeyWindow),@"windowLevel":@(window.windowLevel),@"frame":NSStringFromCGRect(window.frame),@"bounds":NSStringFromCGRect(window.bounds),@"hidden":@(window.hidden),@"alpha":@(window.alpha),@"userInteractionEnabled":@(window.userInteractionEnabled),@"hits":hits}]; } } NSData *json=[NSJSONSerialization dataWithJSONObject:output options:0 error:nil]; [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]; })'''+ "'"+r'''
        value=frame.EvaluateExpression(expr.replace("POINTS",points),options)
        record["expressionError"]=str(value.GetError())
        record["description"]=value.GetObjectDescription()
        if value.GetError().Success() and record["description"]:record["windows"]=json.loads(record["description"])
    except Exception:
        record["exception"]=traceback.format_exc()
    finally:
        error=process.Detach()
        record["detachError"]=str(error)
        record["detached"]=error.Success()
        with open(data["result"],"x") as stream:json.dump(record,stream,indent=2)
        print(json.dumps({"routingResult":data["result"],"detached":record["detached"]}))
'''

if __name__=="__main__":
    args=argparse.ArgumentParser()
    args.add_argument("mode",choices=["strict","routing","date-routing"])
    args.add_argument("--name",required=True)
    args.add_argument("--build",default="reconstructed-build-v1")
    p=args.parse_args()
    BUILD=p.build
    VERIFY_ORIGINAL_APP = p.mode != "strict"
    if not VERIFY_ORIGINAL_APP: APP_SHA=SHA
    DATE_ROUTING=p.mode=="date-routing"
    strict(p.name) if p.mode=="strict" else routing(p.name)
