#!/usr/bin/env python3
"""Native 13-function Calendar projection qualification; no simulator or product mutation."""
from __future__ import annotations
import hashlib,json,math,os,pathlib,re,signal,statistics,subprocess,sys,time,traceback
sys.dont_write_bytecode=True
SOURCE=pathlib.Path("/Users/m1/builds/taskvis-calendar-perf-next-a81ecac4")
ROOT=pathlib.Path("/Users/m1/builds/gsd-calendar-next-a81ecac4")
EVIDENCE=ROOT/"calendar-projection-native-v1"
SHA="9538ffef2b309ee35298420373f339494c5de34b"
sys.path.insert(0,str(ROOT/"source/scripts"))
import calendar_next_native as shared
ENV=shared.ENV
def command(args,timeout=40):
    result=subprocess.run(list(map(str,args)),capture_output=True,text=True,env=ENV,timeout=timeout)
    assert result.returncode==0,{"args":args,"returncode":result.returncode,"stderr":result.stderr[-1500:]}
    return result.stdout
def source_state():
    assert command(["git","-C",SOURCE,"rev-parse","HEAD"]).strip()==SHA
    assert not command(["git","-C",SOURCE,"diff","--name-only"]).strip()
    assert not command(["git","-C",SOURCE,"diff","--cached","--name-only"]).strip()
    result={}
    for item in command(["git","-C",SOURCE,"ls-files","--stage","-z"]).split("\0"):
        if not item:continue
        info,name=item.split("\t",1);mode,blob,stage=info.split();assert stage=="0"
        p=SOURCE/name;data=os.readlink(p).encode() if mode=="120000" else p.read_bytes()
        result[name]={"mode":mode,"sha256":hashlib.sha256(data).hexdigest()}
    return result
def main():
    EVIDENCE.mkdir(mode=0o700)
    record={"started":time.time(),"sourceSHA":SHA,"scope":"original_calendar_projection_only",
            "appInteractionAcceptance":False,"fullHydration15SecondGate":False,"passed":False,
            "controllerSHA256":shared.prior.sha(__file__)}
    before=None;process=None
    try:
        before=source_state();shared.dump(EVIDENCE/"source-before.json",before)
        pins=json.loads((SOURCE/"Package.resolved").read_text())["pins"]
        expected={"advancedkanban":"17c093670ca6198c9b86ed22cf9c7b0d5f527df9",
                  "forcegraph":"55354c76d179a3ebbe58199544442d5f5f10765c",
                  "swiftflow":"b8d018fbe8a7e154bbdc4aaab0dbacfae97ec280"}
        actual={x["identity"].lower():x["state"]["revision"] for x in pins};assert actual==expected
        record["originalDependencyPins"]=actual
        record["toolchain"]=command(["xcrun","swift","--version"])
        expected_functions=[]
        for name in ["TaskCalendarContentsTests.swift","TaskCalendarProjectionTests.swift"]:
            s=(SOURCE/"Tests/TaskVisualizationKitTests"/name).read_text()
            expected_functions+=re.findall(r"func (test[A-Za-z0-9_]+)\(",s)
        assert len(expected_functions)==13 and len(set(expected_functions))==13
        record["expectedFunctions"]=expected_functions
        argv=["xcrun","swift","test","--package-path",str(SOURCE),
              "--scratch-path",str(SOURCE/".build/calendar-projection"),
              "--cache-path",str(SOURCE/".swiftpm-cache"),
              "--manifest-cache","local","--jobs","1","--force-resolved-versions","--skip-update",
              "--filter","TaskCalendar(Contents|Projection)Tests"]
        record["argv"]=argv
        with (EVIDENCE/"test.log").open("xb") as log:
            process=subprocess.Popen(argv,env=ENV,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
            record.update(pid=process.pid,pgid=os.getpgid(process.pid))
            shared.dump(EVIDENCE/"start.json",record)
            try:record["returncode"]=process.wait(timeout=1200)
            except subprocess.TimeoutExpired:
                record["timedOut"]=True;os.killpg(process.pid,signal.SIGTERM)
                try:record["returncode"]=process.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid,signal.SIGKILL);record["returncode"]=process.wait(timeout=15)
        log=(EVIDENCE/"test.log").read_text(errors="replace")
        record["rawLogSHA256"]=shared.prior.sha(EVIDENCE/"test.log")
        record["terminalLines"]=[x for x in log.splitlines() if "Executed " in x or "Test Suite" in x or "CALENDAR_RENDER_BENCHMARK " in x][-20:]
        assert record["returncode"]==0
        passed=[name for name in expected_functions if any(name in line and "Test Case " in line and " passed " in line for line in log.splitlines())]
        assert passed==expected_functions,{"passed":passed,"expected":expected_functions}
        assert re.search(r"Executed 13 tests?, with 0 failures",log)
        record["passedFunctions"]=passed
        reports=[json.loads(line.split("CALENDAR_RENDER_BENCHMARK ",1)[1]) for line in log.splitlines() if "CALENDAR_RENDER_BENCHMARK " in line]
        assert len(reports)==1
        report=reports[0];assert report["scope"]=="original_calendar_render_projection_only" and report["tasks"]==10000 and report["iterations"]==7
        old=report["baselineSeconds"];new=report["candidateSeconds"]
        assert len(old)==len(new)==7 and all(math.isfinite(x) and x>0 for x in old+new)
        reduction=100*(statistics.median(old)-statistics.median(new))/statistics.median(old)
        assert abs(reduction-report["medianReductionPercent"])<0.00001
        report["pairedCandidateWins"]=sum(b<a for a,b in zip(old,new))
        report["allCandidateSamplesBelowAllBaselineSamples"]=max(new)<min(old)
        record["benchmark"]=report
        shared.dump(EVIDENCE/"benchmark.json",report)
        record["passed"]=True
    except Exception:
        record["exception"]=traceback.format_exc()
    finally:
        if process is not None and process.poll() is None:
            os.killpg(process.pid,signal.SIGTERM)
            try:process.wait(timeout=15)
            except subprocess.TimeoutExpired:os.killpg(process.pid,signal.SIGKILL);process.wait(timeout=15)
        record["childReaped"]=process is None or process.poll() is not None
        try:
            if before is not None:
                after=source_state();shared.dump(EVIDENCE/"source-after.json",after)
                assert after==before;record["sourceUnchanged"]=True
            if process is not None:
                listing=command(["/bin/ps","-axo","pid,pgid,command"])
                owned=[line for line in listing.splitlines()[1:] if len(line.split(None,2))>=2 and line.split(None,2)[1]==str(process.pid)]
                record["remainingOwnedProcesses"]=owned;assert not owned
        except Exception:
            record["integrityFailure"]=traceback.format_exc();record["passed"]=False
        record["finished"]=time.time();record["seconds"]=record["finished"]-record["started"]
        shared.dump(EVIDENCE/"result.json",record)
        print(json.dumps({k:record.get(k) for k in ["passed","sourceSHA","seconds","exception","integrityFailure","benchmark"]}),flush=True)
    return 0 if record["passed"] else 1
if __name__=="__main__":sys.exit(main())
