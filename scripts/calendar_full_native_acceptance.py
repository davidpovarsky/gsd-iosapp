#!/usr/bin/env python3
"""Original full Calendar UI/SQLite acceptance on frozen 016/adaf native Products."""
from __future__ import annotations
import hashlib,importlib.util,json,os,pathlib,subprocess,sys,time,traceback
sys.dont_write_bytecode=True
ROOT=pathlib.Path("/Users/m1/builds/gsd-calendar-next-a81ecac4")
SOURCE=ROOT/"source"
EXPECTED="016b833d81ce9192e4d262745cadfb19d2a3c430"
CONTROLLER=pathlib.Path("/Users/m1/builds/gsd-visual-dashboard-5ddbb-20261204/calendar-close-stage-74a9b9e/controller")
sys.path.insert(0,str(SOURCE/"scripts"))
import calendar_next_native as base
base.BUILD="product-inspector-layout-build-v1"
base.VERIFY_ORIGINAL_APP=False
base.APP_SHA=EXPECTED
sys.path.insert(0,str(CONTROLLER))
import calendar_native_driver_v1 as full
from gsd_calendar_checkpoint_observer_v1 import CalendarDatabaseObserver
EVIDENCE=ROOT/"full-calendar-phone-en-v1"
def current_manifest():
    assert base.command(["git","-C",SOURCE,"rev-parse","HEAD"]).strip()==EXPECTED
    assert not base.command(["git","-C",SOURCE,"diff","--name-only"]).strip()
    assert not base.command(["git","-C",SOURCE,"diff","--cached","--name-only"]).strip()
    files={}
    for item in base.command(["git","-C",SOURCE,"ls-files","--stage","-z"]).split("\0"):
        if not item: continue
        meta,name=item.split("\t",1);mode,blob,stage=meta.split()
        assert stage=="0"
        p=SOURCE/name
        data=os.readlink(p).encode() if mode=="120000" else p.read_bytes()
        files[name]={"mode":mode,"sha256":hashlib.sha256(data).hexdigest()}
    return {"commit":EXPECTED,"tree":base.command(["git","-C",SOURCE,"rev-parse","HEAD^{tree}"]).strip(),"files":files}
def main():
    EVIDENCE.mkdir(mode=0o700)
    rec={"kind":"original_full_calendar_native_profile","startedUTC":full.now(),
         "sourceSHA":EXPECTED,"kitSHA":"adaf2796c40172f37f2dbf789562e29f7192c4df",
         "controllerSHA256":full.sha(__file__),"profile":"phone-en","passed":False,
         "scope":"one_original_full_calendar_profile_not_all_visual_or_release_gates"}
    manager=observer=None;device=None;manifest=None;products=None
    try:
        assert base.SHA==EXPECTED
        rec["strictSource"]=base.actual_source()
        hashes={"calendar_native_driver_v1.py":"762c7df52cb5c87d7feec20cb196de6f8c0d569ee05f87e1570bc944268b576e",
                "gsd_calendar_checkpoint_observer_v1.py":"65da16f39db72559cbc403f482060e03ec7d32e5fa42ce64908d1744ca0d9dc4",
                "gsd_native_readonly_state_v1.py":"05b6e29327ccab69b2d41b6e54d79b7dcaac84248936d4149ccd2903f93f4b81",
                "gsd_presentation_checkpoint_observer_v1.py":"eb8c55f171689676d43cf30993f614a122038300addde32a1eb3d0dbee1d6999"}
        assert all(full.sha(CONTROLLER/k)==v for k,v in hashes.items())
        rec["originalControllerHashes"]=hashes
        manifest=current_manifest();base.dump(EVIDENCE/"source-manifest.json",manifest)
        rec["sourceBefore"]=full.source_guard(SOURCE,manifest)
        rec["sdkBefore"]=full.sdk_state(SOURCE,base.ENV)
        buildpath=ROOT/base.BUILD/"build-result.json"
        built=json.loads(buildpath.read_text());assert built["source"]==EXPECTED and built["success"] and built["productsFrozen"]
        rec["buildReceiptSHA256"]=full.sha(buildpath)
        products=base.products()
        rec["productsManifestSHA256"]=full.sha(ROOT/base.BUILD/"products-manifest.json")
        assert rec["productsManifestSHA256"]=="1bdb07e358091087956da41407867d7b1e12c985afbbb2fb08b7d7ad68791cc9"
        xctestruns=list(products.glob("*.xctestrun"));assert len(xctestruns)==1
        rec["targetPaths"]=base.native.verify_xctestrun(xctestruns[0],products)
        rec["toolchain"]=base.native.probe_toolchain(pathlib.Path("/Applications/Xcode.app/Contents/Developer"),base.native.DRIVER_VERSION)
        owned=EVIDENCE/"owned-device";owned.mkdir(mode=0o700)
        manager=base.native.OwnedDevices(owned,base.ENV)
        runtime=base.native.required_runtime(manager.before,full.RUNTIME,"27.0","24A434")
        family,language,typeid=full.PROFILES["phone-en"]
        dtype=[x for x in manager.before["devicetypes"] if x["identifier"]==typeid]
        assert len(dtype)==1 and typeid in {x["identifier"] for x in runtime["supportedDeviceTypes"]}
        device=manager.create(runtime,dtype[0],"Next-Calendar-Full-a81ecac4",language)
        rec.update(simulator=device,deviceFamily=family,language=language,runtime=runtime)
        base.dump(EVIDENCE/"start.json",rec)
        manager.boot_install(device,products/rec["targetPaths"]["UITargetAppPath"],language)
        artifacts=EVIDENCE/"native-artifacts";artifacts.mkdir(mode=0o700)
        relative="calendar-phone-en/calendar-persistence.json"
        observer=CalendarDatabaseObserver(source_sha=EXPECTED,device=device,artifacts=artifacts,
            relative_observation=relative,evidence=EVIDENCE/"database-checkpoints",environment=base.ENV)
        observer.start()
        variables={"GSD_SYSTEM_SURFACE_FRESH_SIMULATOR":"1","GSD_SYSTEM_SURFACE_APP_SOURCE":EXPECTED,
           "GSD_SYSTEM_SURFACE_SIMULATOR_UDID":device,"GSD_SYSTEM_SURFACE_ARTIFACTS":str(artifacts),
           "GSD_TEST_LANGUAGE":language,"GSD_CALENDAR_DEVICE_FAMILY":family}
        argv=base.test_config(EVIDENCE,products,full.METHOD,device,variables)
        assert "--demo-" not in (EVIDENCE/"focused.xctestrun").read_text()
        rec["xctestrunSHA256"]=full.sha(EVIDENCE/"focused.xctestrun")
        rec["execution"]=full.run_logged(argv,EVIDENCE/"test.log",environment=base.ENV,timeout=1800)
        observer.close();rec["databaseObserver"]=observer.summary()
        observation=artifacts/relative
        if observation.exists():rec["nativeObservation"]=json.loads(observation.read_text())
        assert rec["execution"]["returncode"]==0
        rec["databaseValidation"]=observer.validate()
        observed=rec["nativeObservation"]
        assert observed["passed"] is True and observed["sourceSHA"]==EXPECTED and observed["simulator"]==device
        assert observed["checks"]==full.CHECKS and observed["deviceFamily"]==family and observed["language"]==language
        assert all(observed[k] is False for k in ["demoSeed","inMemoryStore","personalAccount","plannedDateClaim"])
        assert len(observed["tasks"])==3 and len({x["id"] for x in observed["tasks"]})==3
        rec["observationSHA256"]=full.sha(observation)
        rec["captures"]={}
        for name in full.CAPTURES:
            png=artifacts/pathlib.Path(relative).parent/(name+".png");ax=png.with_suffix(".accessibility.txt")
            rec["captures"][name]={"png":base.native.png(png),"accessibilitySHA256":full.sha(ax),"accessibilityBytes":ax.stat().st_size}
            assert ax.stat().st_size>0
        summary_result=full.short_command(["xcrun","xcresulttool","get","test-results","summary","--path",str(EVIDENCE/"Calendar.xcresult"),"--compact"],environment=base.ENV,timeout=120)
        base.dump(EVIDENCE/"xcresult-summary-command.json",summary_result)
        assert summary_result["returncode"]==0
        summary=json.loads(summary_result["stdout"]);base.dump(EVIDENCE/"xcresult-summary.json",summary)
        rec["actualMethod"]=base.native.exact_test_summary(summary,(EVIDENCE/"test.log").read_text(errors="replace"),[full.METHOD])
        assert full.sha(EVIDENCE/"focused.xctestrun")==rec["xctestrunSHA256"]
        rec["passed"]=True
    except Exception:
        rec["exception"]=traceback.format_exc()
    finally:
        if observer:observer.close();rec["databaseObserverFinal"]=observer.summary()
        try:
            if manifest:
                rec["sourceAfter"]=full.source_guard(SOURCE,manifest);assert current_manifest()==manifest
                rec["sdkAfter"]=full.sdk_state(SOURCE,base.ENV);assert rec["sdkAfter"]==rec["sdkBefore"]
            if products:
                assert full.tree_manifest(products)==json.loads((ROOT/base.BUILD/"products-manifest.json").read_text())
                rec["productsUnchanged"]=True
        except Exception:
            rec["integrityFailure"]=traceback.format_exc();rec["passed"]=False
        rec["ownedDevicesRetained"]={}
        if manager:
            for owned_id in manager.devices:
                try:
                    assert owned_id not in manager.before_ids
                    state=manager.inventory(cleanup=True)
                    item=next(x for group in state["devices"].values() for x in group if x["udid"]==owned_id)
                    if item["state"]!="Shutdown":
                        result=base.shutdown(owned_id);assert result["returncode"]==0,result
                    after=manager.inventory(cleanup=True)
                    item=next(x for group in after["devices"].values() for x in group if x["udid"]==owned_id)
                    assert item["state"]=="Shutdown"
                    rec["ownedDevicesRetained"][owned_id]={"retained":True,"state":item["state"]}
                except Exception:
                    rec.setdefault("shutdownErrors",[]).append(traceback.format_exc());rec["passed"]=False
        rec["finishedUTC"]=full.now()
        base.dump(EVIDENCE/"result.json",rec)
        print(json.dumps({"evidence":str(EVIDENCE),"passed":rec["passed"],"simulator":device,
            "exception":rec.get("exception"),"nativeFailure":rec.get("nativeObservation",{}).get("failure")}),flush=True)
    return 0 if rec["passed"] else 1
if __name__=="__main__":sys.exit(main())
