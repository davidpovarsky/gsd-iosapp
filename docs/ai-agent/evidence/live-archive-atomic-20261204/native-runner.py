import pathlib,subprocess,hashlib,json,datetime,time,sys
p=pathlib.Path('/Users/m1/builds/gsd-dependency-ffe07f-20261204')
phase,filter_names,base,expected_json,label=sys.argv[1:6]
expected=json.loads(expected_json)
for rel,sha in expected.items(): assert hashlib.sha256((p/rel).read_bytes()).hexdigest()==sha,rel
assert not (p/(phase+'-result.json')).exists()
command=['swift','test','--package-path',str(p/'GSDKit'),'--scratch-path',str(p/'.build'),'--cache-path',str(p/'.swiftpm-cache'),'--disable-automatic-resolution','--jobs','2','--filter',filter_names]
receipt={'startedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'command':command,'phase':label,'baseGitSHA':base,'verifiedSHA256':expected,'beforeDisk':subprocess.check_output(['df','-k',str(p)],text=True)}
(p/(phase+'-start.json')).write_text(json.dumps(receipt,indent=2)+'\n')
start=time.monotonic()
with (p/(phase+'.log')).open('w') as out: result=subprocess.run(command,stdout=out,stderr=subprocess.STDOUT,timeout=550)
receipt.update({'exitCode':result.returncode,'elapsedSeconds':time.monotonic()-start,'finishedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'logSHA256':hashlib.sha256((p/(phase+'.log')).read_bytes()).hexdigest()})
(p/(phase+'-result.json')).write_text(json.dumps(receipt,indent=2)+'\n')
print(json.dumps(receipt))
log=(p/(phase+'.log')).read_text()
print('\n'.join(line for line in log.splitlines() if len(line)<1600 and any(x in line for x in ['error:','passed after','failed after','Test run','recorded an issue','Build complete','TIMER ','LIMIT ','SAVED ','SNOOZE ','TRASH ','COMPLETION ','EDITOR_SAVE ','ARCHIVE_LIVE '])))
