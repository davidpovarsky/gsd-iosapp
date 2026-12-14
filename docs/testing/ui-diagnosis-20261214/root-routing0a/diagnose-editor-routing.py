# Derived diagnostic controller: original selector and its 600s allowance remain unchanged.
# Product acceptance stays with the separately preserved original controller and 6/8 results.
import concurrent.futures,json,os,pathlib,signal,subprocess,sys
from uuid import UUID
import hashlib
root=pathlib.Path(sys.argv[1])
phase=sys.argv[2]
assert phase=='rich-routing-diagnostic', 'This is an isolated diagnostic runner, not the acceptance controller'
lor=phase.startswith('lorvex')
out=root/('acceptance-'+phase)
out.mkdir()
sha=(root/'source-sha.txt').read_text().strip()
runfiles=list((root/'DD/Build/Products').glob('*.xctestrun'))
assert len(runfiles)==1,runfiles
runtime='com.apple.CoreSimulator.SimRuntime.iOS-27-'+('2' if lor else '0')
inv=json.loads(subprocess.check_output(['xcrun','simctl','list','-j'],timeout=35))
targets={t['identifier'] for t in inv['devicetypes']}
assert any(r['identifier']==runtime and r['isAvailable'] for r in inv['runtimes'])
def device_type(family):
 choices=['iPhone-17-Pro'] if family=='iphone' else ['iPad-Pro-13-inch-M5-12GB'] if lor else ['iPad-Pro-13-inch-M5-12GB','iPad-Pro-13-inch-M5']
 return next('com.apple.CoreSimulator.SimDeviceType.'+n for n in choices if 'com.apple.CoreSimulator.SimDeviceType.'+n in targets)
def run(args,secs,log,env=None):
 with log.open('wb') as f:
  p=subprocess.Popen(args,stdout=f,stderr=subprocess.STDOUT,start_new_session=True,env=env)
  try:return p.wait(timeout=secs),False
  except subprocess.TimeoutExpired:
   for sig,delay in [(signal.SIGTERM,15),(signal.SIGKILL,8)]:
    try:os.killpg(p.pid,sig)
    except ProcessLookupError:break
    try:p.wait(timeout=delay);break
    except subprocess.TimeoutExpired:pass
   return p.poll(),True
def save(f,d):f.write_text(json.dumps(d,indent=2)+'\n')
def selectors(line,target):
 return [[target+'/'+entry] for entry in line.split()]
rich=selectors('RichTaskContentTests/testMixedContentAndInteractiveValuesSurviveSaveAndReopen RichTaskContentTests/testContentActionCompletesTheCanonicalTask','GSDScreenshotTests')
core=selectors('TaskWorkspaceIntegrationTests/testVisualTaskCompletionSurvivesRelaunch TaskMatrixIntegrationTests/testMatrixCanonicalEditsAndCancellationSurviveRelaunch TaskWorkspaceInteractionIntegrationTests/testRealZoomAndBoardActionsPreserveCanonicalTasks RichContentIntegrationTests/testTaskContentPersistsOriginalControlsAndPerformsCanonicalAction RichContentIntegrationTests/testReminderContentPersistsAndReschedulesTheSameReminder RichContentIntegrationTests/testEditableTableCommitsOriginalStateAndNativeChartFitsTaskContent','LorvexMobileUITests')
host=[['LorvexMobileUITests/HanlinSDKIntegrationTests/'+s for s in 'testOriginalComposerInsideLorvex testHebrewCloudAndChatGPTSettings testMCPConnectionUsesCloudAccount testChatGPTSignInCanBeCancelledAndRestarted'.split()]]
today=[['LorvexMobileUITests/TodayEnvironmentIntegrationTests/'+s] for s in 'testSunArcRemainsThroughEmptyTodayTaskCreationAndRestart testOriginalCitySearchClearChangeAndIndependentSettingsPersist testOriginalForecastAndSkyPreserveCalendarTasksAndHanlin'.split()]
profiles=[(a+'-'+b,a,b) for a in ('ipad','iphone') for b in ('en','he')]

def collect_routing_trace(dev,d):
 result={'scope':'isolated diagnostic metadata only','files':[]}
 log=d/'routing-container.log'
 rc,timed=run(['xcrun','simctl','get_app_container',dev,'com.itorah.gsd','data'],20,log)
 result['container_query']=[rc,timed]
 if rc!=0 or timed:return result
 container=pathlib.Path(log.read_text().strip())
 trace=container/'tmp/gsd-editor-routing-diagnostic-v1'
 if not trace.is_dir() or trace.is_symlink():
  result['status']='MISSING';return result
 target=d/'routing-trace';target.mkdir(exist_ok=True)
 allowed={'schema','event','sequence','pid','unixTime','uptime','sceneID','routeID','editorID','state','pendingCount','allowed','hasTitle'}
 for p in sorted(trace.glob('trace-*.jsonl')):
  if p.is_symlink() or not p.is_file():continue
  data=p.read_bytes()
  assert len(data)<=192*1024
  records=[json.loads(line)for line in data.splitlines()if line]
  assert len(records)<=96 and all(set(row)<=allowed and row.get('schema')=='gsd-editor-routing-diagnostic-v1'for row in records)
  (target/p.name).write_bytes(data)
  result['files'].append({'name':p.name,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'events':len(records),'source_stable_after_copy':p.read_bytes()==data})
 result['status']='COPIED'if result['files']else'MISSING'
 return result

def profile(job):
 name,family,lang,batches,budget=job
 d=out/name;d.mkdir()
 r=dict(profile=name,source=sha,runtime=runtime,cases=[],status='RUNNING')
 dev=None
 try:
  log=d/'create.log'
  assert run(['xcrun','simctl','create','naama-v5-'+phase+'-'+name,device_type(family),runtime],35,log)==(0,False)
  dev=str(UUID(log.read_text().strip())).upper()
  r['ownedDevice']=dev;save(d/'receipt.json',r)
  assert run(['xcrun','simctl','boot',dev],70,d/'boot.log')==(0,False)
  assert run(['xcrun','simctl','bootstatus',dev,'-b'],300,d/'bootstatus.log')==(0,False)
  env=dict(os.environ,TEST_RUNNER_LORVEX_TEST_LANGUAGE=lang,TEST_RUNNER_LORVEX_TEST_SOURCE_SHA=sha,TEST_RUNNER_LORVEX_TEST_RUN_ID='a6e3a837-'+name,TEST_RUNNER_RICH_CONTENT='1',TEST_RUNNER_RICH_CONTENT_LANGUAGE=lang)
  for ix,sel in enumerate(batches,1):
   xc=d/(f'{ix}.xcresult'); path=d/(f'{ix}.json')
   cmd=['xcodebuild','test-without-building','-xctestrun',str(runfiles[0]),'-destination','platform=iOS Simulator,id='+dev,'-destination-timeout','90','-parallel-testing-enabled','NO','-collect-test-diagnostics','never','-testLanguage',lang,'-testRegion','IL' if lang=='he' else 'US','-resultBundlePath',str(xc),*['-only-testing:'+q for q in sel]]
   rc,timed=run(cmd,budget,d/(f'{ix}.log'),env)
   summary={}
   if xc.exists() and run(['xcrun','xcresulttool','get','test-results','summary','--path',str(xc)],90,path)==(0,False):
    summary=json.loads(path.read_text())
   passed=rc==0 and not timed and summary.get('totalTestCount')==summary.get('passedTests')==len(sel) and all(summary.get(k,0)==0 for k in ('failedTests','skippedTests','expectedFailures'))
   r['cases'].append(dict(selectors=sel,exit=rc,timedOut=timed,summary=summary,passed=passed))
   print(name,sel,rc,'PASS' if passed else 'FAIL',flush=True)
   save(d/'receipt.json',r)
   r['routingDiagnostic']=collect_routing_trace(dev,d)
   save(d/'receipt.json',r)
   if timed:break
  r['status']='PASS' if len(r['cases'])==len(batches) and all(c['passed'] for c in r['cases']) else 'FAIL'
 except Exception as e:
  r['status']='INFRA_FAILED';r['error']=str(e)
 finally:
  if dev:
   r['shutdown']=run(['xcrun','simctl','shutdown',dev],90,d/'shutdown.log')
   save(d/'receipt.json',r)
   # The result bundles and logs outlive the disposable, newly created device.
   if r['shutdown']==(0,False) and r['cases']:
    r['disposableDeviceCleanup']=run(['xcrun','simctl','delete',dev],90,d/'delete-owned-device.log')
  save(d/'receipt.json',r)
 return r
if phase=='rich-routing-diagnostic':
 jobs=[('ipad-en','ipad','en',rich[:1],600)]
elif phase=='lorvex-original':
 jobs=[(*f,core,900) for f in profiles]+[('host-ipad-en','ipad','en',host,1200)]
elif phase=='lorvex-today':
 jobs=[(f'today-{i}','iphone','en',[a],1200) for i,a in enumerate(today,1)]
else:raise SystemExit(2)
with concurrent.futures.ThreadPoolExecutor(max_workers=2 if lor else 1) as pool:
 receipts=list(pool.map(profile,jobs))
save(out/'summary.json',dict(source=sha,phase=phase,profiles=receipts))
raise SystemExit(0 if all(r['status']=='PASS' for r in receipts) else 1)

