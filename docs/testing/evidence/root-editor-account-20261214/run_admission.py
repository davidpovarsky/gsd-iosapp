import subprocess, json, time, resource, sys
from pathlib import Path
root=Path("/Users/m1/builds/gsd-root-editor-naama-v5-c82b4f9b")
mode=sys.argv[1]
assert mode in ["unbound-control","candidate"]
command=["xcrun","swift","test","--package-path",str(root/"admission"),"--scratch-path",str(root/"swift-build"),"--jobs","3"]
if mode=="unbound-control": command += ["-Xswiftc","-DGSD_ROOT_EDITOR_UNBOUND_CONTROL"]
command += ["--filter","GSDWorkspaceMutationAdmissionTests"]
before=subprocess.check_output(["df","-k","/System/Volumes/Data"],text=True)
started=time.time()
with (root/(mode+".log")).open("w") as log:
    result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,cwd=root)
receipt={"command":command,"mode":mode,"exit":result.returncode,"started_at":started,"finished_at":time.time(),"elapsed":time.time()-started,"max_rss":resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss,"disk_before":before,"disk_after":subprocess.check_output(["df","-k","/System/Volumes/Data"],text=True)}
(root/(mode+"-result.json")).write_text(json.dumps(receipt,indent=2))
