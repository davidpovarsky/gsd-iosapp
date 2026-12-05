#!/usr/bin/env python3
"""Run unchanged GSD release tests against frozen, source-bound Apple products.
Uses the original command runner, test selection and 1200/1800/600-second budgets.
Disposable devices are shut down and retained for evidence instead of deleted.
"""
from pathlib import Path
import hashlib,json,os,re,subprocess,sys,time
ROOT=Path('/Users/m1/builds/gsd-next-cloud-a81ecac4')
EVIDENCE=Path('/Users/m1/builds/gsd-next-cloud-evidence-a81ecac4')
source,build_tag,tag,family,language,mode=sys.argv[1:7]
assert re.fullmatch('[0-9a-f]{40}',source)
assert re.fullmatch('[A-Za-z0-9-]+',tag) and re.fullmatch('[A-Za-z0-9-]+',build_tag)
assert family in ['iPhone','iPad'] and language in ['he','en'] and mode in ['base','mixed','action']
sys.path.insert(0,str(ROOT/'scripts'))
from gsd_native_acceptance import run
from gsd_simulator_smoke import devices_for_runtime
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def head():return subprocess.check_output(['git','-C',str(ROOT),'rev-parse','HEAD'],text=True).strip()
assert head()==source
build=json.loads((EVIDENCE/(build_tag+'-result.json')).read_text())
assert build['buildAccepted'] and build['source']==source and build['buildNumber']=='52'
assert build['sdk']=='f94d954488fc541da238592d45ffdee00c8bd3ef'
expected_inputs=json.loads((EVIDENCE/(build_tag+'-inputs.json')).read_text())
def source_matches():
    for name,proof in expected_inputs.items():
        p=ROOT/name
        if 'symlink' in proof:
            if not p.is_symlink() or os.readlink(p)!=proof['symlink']:return False
        elif not p.is_file() or p.stat().st_size!=proof['size'] or sha(p)!=proof['sha256']:return False
    return head()==source
def manifest(base):
    result={}
    for parent,dirs,names in os.walk(base):
        for name in names:
            p=Path(parent)/name
            result[str(p.relative_to(base))]={'symlink':os.readlink(p)} if p.is_symlink() else {'size':p.stat().st_size,'sha256':sha(p)}
    return result
def save(p,value):Path(p).write_text(json.dumps(value,sort_keys=True,indent=2)+'\n')
assert source_matches()
folder=EVIDENCE/tag;folder.mkdir()
(folder/'.storage-pin').write_text('Retain original device, xcresult, screenshots, frozen Products and source witnesses. Root conv-a81ecac4.\n')
products=folder/'DerivedData/Build/Products';products.mkdir(parents=True)
original_products=Path(build['xctestrun'][0]).parent
subprocess.run(['/bin/cp','-cR',str(original_products)+'/.',str(products)],check=True,timeout=90)
expected_products={x['path'].removeprefix('Build/Products/'):{k:v for k,v in x.items() if k!='path'} for x in json.loads((EVIDENCE/(build_tag+'-products.json')).read_text())}
before=manifest(products)
assert before==manifest(original_products)==expected_products
save(folder/'products-before.json',before)
xctestruns=list(products.glob('*.xctestrun'));assert len(xctestruns)==1
cloud=mode=='base' and family=='iPad' and language=='he'
if mode=='base':
    test_class='GSDCloudReleaseUITests'
    tests=['test01LocalizedNavigationEditorChartsAndRTL','test03LocalizedWidgetView','test04LocalizedHanlinProvidersAndChatGPTAccount']
    if cloud:tests.append('test02CloudChangesArriveAfterClosedAppAndLocalChangesUpload')
    budget=1800 if cloud else 1200
else:
    test_class='RichTaskContentTests'
    tests=['testMixedContentAndInteractiveValuesSurviveSaveAndReopen' if mode=='mixed' else 'testContentActionCompletesTheCanonicalTask']
    budget=600
receipt={'source':source,'sdk':build['sdk'],'kit':build['kit'],'buildNumber':'52','family':family,'language':language,'mode':mode,'selectedTests':tests,'testClass':test_class,'commandTimeoutSeconds':budget,'passed':False,'full21Claim':False,'sourceInputsCount':len(expected_inputs),'buildReceiptSHA256':sha(EVIDENCE/(build_tag+'-result.json')),'productsManifestSHA256':sha(folder/'products-before.json'),'testDriverSHA256':sha(__file__),'originalRunnerSHA256':sha(ROOT/'scripts/gsd_native_acceptance.py'),'startedUTC':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())}
device_id=None
try:
    inventory=json.loads(run(['xcrun','simctl','list','--json'],folder/'inventory.log',timeout=35))
    runtime=next(r for r in inventory['runtimes'] if r.get('isAvailable') and r.get('buildversion')=='24A434' and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-'))
    device=devices_for_runtime(inventory,runtime)[family]
    device_id=run(['xcrun','simctl','create','GSD52-'+tag,device['identifier'],runtime['identifier']],folder/'create.log').strip()
    receipt.update({'simulatorId':device_id,'runtime':runtime['version'],'runtimeBuild':runtime['buildversion'],'deviceType':device['name']})
    save(folder/'receipt.json',receipt)
    run(['xcrun','simctl','boot',device_id],folder/'boot.log')
    run(['xcrun','simctl','bootstatus',device_id,'-b'],folder/'bootstatus.log',timeout=300)
    command=['xcodebuild','test-without-building','-xctestrun',str(xctestruns[0]),'-destination','platform=iOS Simulator,id='+device_id,'-destination-timeout','90','-parallel-testing-enabled','NO','-collect-test-diagnostics','never','-resultBundlePath',str(folder/'Results.xcresult'),'-testLanguage',language,'-testRegion','IL' if language=='he' else 'US']
    command.extend('-only-testing:GSDScreenshotTests/'+test_class+'/'+name for name in tests)
    environment=os.environ.copy()
    if mode=='base':
        environment.update({'TEST_RUNNER_GSD_TEST_LANGUAGE':language,'TEST_RUNNER_GSD_SCREENSHOT_DIR':str(folder/'screenshots'),'TEST_RUNNER_GSD_CLOUD_SYSTEM_TEST':'1' if cloud else '0','TEST_RUNNER_GSD_CLOUD_TEST_BASE':'https://torah-social.tail0a6c7d.ts.net:10000/gsd-cloud'})
    else:environment.update({'TEST_RUNNER_RICH_CONTENT':'1','TEST_RUNNER_RICH_CONTENT_LANGUAGE':language})
    receipt['command']=command;save(folder/'receipt.json',receipt)
    start=time.monotonic()
    try:
        log=run(command,folder/'xcodebuild.log',timeout=budget,env=environment)
    except Exception as error:
        receipt['testError']=type(error).__name__+': '+str(error)
        log=(folder/'xcodebuild.log').read_text() if (folder/'xcodebuild.log').exists() else ''
    receipt['testSeconds']=time.monotonic()-start
    result=folder/'Results.xcresult'
    if result.exists():
        summary=json.loads(run(['xcrun','xcresulttool','get','test-results','summary','--path',str(result)],folder/'summary.log',timeout=40))
        save(folder/'summary.json',summary);receipt['summary']=summary
        terminal_counts={name:len(re.findall(r'(?im)^.*Test [Cc]ase.*\b'+re.escape(name)+r'\b.*\bpassed\b',log)) for name in tests}
        receipt['passedTerminalCounts']=terminal_counts
        receipt['passed']=('testError' not in receipt and summary.get('result')=='Passed' and summary.get('totalTestCount')==len(tests) and summary.get('passedTests')==len(tests) and summary.get('failedTests')==0 and summary.get('skippedTests')==0 and summary.get('expectedFailures')==0 and all(n==1 for n in terminal_counts.values()))
except Exception as error:
    receipt['controllerError']=type(error).__name__+': '+str(error)
finally:
    receipt['sourceUnchanged']=source_matches()
    receipt['productsUnchanged']=manifest(products)==before
    receipt['passed']=receipt['passed'] and receipt['sourceUnchanged'] and receipt['productsUnchanged']
    if device_id:
        try:run(['xcrun','simctl','shutdown',device_id],folder/'shutdown.log',timeout=60,check=False)
        except Exception as error:receipt['shutdownError']=type(error).__name__+': '+str(error);receipt['passed']=False
    receipt['retainedSimulator']=device_id
    receipt['screenshots']=[{'path':str(p.relative_to(folder)),'size':p.stat().st_size,'sha256':sha(p)} for p in (folder/'screenshots').rglob('*.png')] if (folder/'screenshots').exists() else []
    receipt['finishedUTC']=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())
    if (folder/'xcodebuild.log').exists():receipt['logSHA256']=sha(folder/'xcodebuild.log')
    save(folder/'receipt.json',receipt)
    print(json.dumps(receipt),flush=True)
raise SystemExit(0 if receipt['passed'] else 1)
