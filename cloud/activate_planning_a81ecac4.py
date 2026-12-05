#!/usr/bin/env python3
"""Activate only the qualified GSD runtime; service controls remain with SentinelX."""
from pathlib import Path
import datetime,hashlib,importlib.util,json,os,shutil,sqlite3,subprocess,sys,urllib.request
BASE=Path('/mnt/development/projects/gsd-cloud')
STAGE=Path('/mnt/development/projects/gsd-next-deploy-a81ecac4')
SOURCE='0d0a1a055e5cd471606cccf94fc53d850aee8668'
SDK='f94d954488fc541da238592d45ffdee00c8bd3ef'
ENDPOINT='https://torah-social.tail0a6c7d.ts.net:10000/gsd-cloud'
TABLES=['users','tasks','gsd_library','gsd_dataset_state','gsd_dataset_resets']
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def write_new(p,value):
    with Path(p).open('x') as f:
        os.chmod(p,0o600);json.dump(value,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
def active(name):
    return subprocess.run(['systemctl','is-active',name],text=True,capture_output=True,timeout=10).stdout.strip()
def snapshot(columns=None):
    out={};cols={}
    with sqlite3.connect(BASE.joinpath('pb_data/data.db').as_uri()+'?mode=ro',uri=True) as db:
        assert db.execute('pragma integrity_check').fetchone()[0]=='ok'
        for table in TABLES:
            names=columns[table] if columns else [x[1] for x in db.execute('pragma table_info("'+table+'")')]
            cols[table]=names
            quoted=','.join('"'+name.replace('"','""')+'"' for name in names)
            rows=db.execute('select '+quoted+' from "'+table+'" order by id').fetchall()
            encoded=json.dumps(rows,ensure_ascii=False,separators=(',',':'),default=lambda v:{'blob':v.hex()}).encode()
            out[table]={'count':len(rows),'sha256':hashlib.sha256(encoded).hexdigest()}
    return {'columns':cols,'tables':out}
def runtime_matches(manifest):
    for name,proof in manifest['files'].items():
        f=BASE/name
        assert f.is_file() and not f.is_symlink() and sha(f)==proof['sha256'],'Installed runtime mismatch: '+name
def replace_file(target,content,mode,uid,gid):
    temp=target.with_name('.next-a81ecac4-'+target.name)
    with temp.open('xb') as f:
        os.fchmod(f.fileno(),mode);os.fchown(f.fileno(),uid,gid)
        f.write(content);f.flush();os.fsync(f.fileno())
    os.replace(temp,target)
    fd=os.open(target.parent,os.O_RDONLY)
    try:os.fsync(fd)
    finally:os.close(fd)
def main():
    assert os.uname().nodename=='torah-social' and os.geteuid()==0
    os.umask(0o077)
    phase=sys.argv[1]
    manifest=json.loads((STAGE/'manifest.json').read_text())
    assert manifest['source']==SOURCE and manifest['sdk']==SDK
    for name,proof in manifest['files'].items():
        f=STAGE/'runtime'/name
        assert f.is_file() and not f.is_symlink() and sha(f)==proof['sha256']
    if phase=='install':
        assert active('gsd-cloud-gateway')=='inactive' and active('gsd-pocketbase')=='inactive'
        assert not (STAGE/'installed.json').exists()
        expected=json.loads((STAGE/'expected-production-before.json').read_text())
        for name,digest in expected.items():
            f=BASE/name
            assert (sha(f) if f.exists() else None)==digest,'Production changed: '+name
            assert not f.is_symlink()
        before=snapshot();write_new(STAGE/'private-before-dataset.json',before)
        helper=BASE/'backup.py'
        assert sha(helper)=='efea842528ce51a2f8a358c47216419b97bab5c8f46520720e690352f09e4e4a'
        spec=importlib.util.spec_from_file_location('original_gsd_backup',helper)
        mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
        archive=mod.backup(BASE,STAGE/'private-backups',10)
        counts=mod.verify(archive)
        assert counts=={t:before['tables'][t]['count'] for t in ['users','tasks','gsd_library']}
        proof={'sourceRevision':SOURCE,'sdkRevision':SDK,'backup':str(archive),'backupSHA256':sha(archive),'restoreVerified':True,'counts':counts}
        write_new(STAGE/'backup-receipt.json',proof)
        rollback=STAGE/'private-runtime-before';rollback.mkdir(mode=0o700)
        changed=[];original={}
        for name,want in manifest['files'].items():
            if expected[name]==want['sha256']:continue
            f=BASE/name
            if f.exists():
                info=f.stat();original[name]={'present':True,'mode':info.st_mode&0o777,'uid':info.st_uid,'gid':info.st_gid,'sha256':sha(f)}
                old=rollback/name;old.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(f,old)
            else:
                info=f.parent.stat();original[name]={'present':False,'mode':0o644,'uid':info.st_uid,'gid':info.st_gid}
            changed.append(name)
        write_new(STAGE/'private-runtime-before.json',original)
        try:
            for name in changed:
                m=original[name];replace_file(BASE/name,(STAGE/'runtime'/name).read_bytes(),m['mode'],m['uid'],m['gid'])
            runtime_matches(manifest)
        except BaseException:
            for name,m in original.items():
                if m['present']:replace_file(BASE/name,(rollback/name).read_bytes(),m['mode'],m['uid'],m['gid'])
                elif (BASE/name).exists() and sha(BASE/name)==manifest['files'][name]['sha256']:(BASE/name).unlink()
            raise
        receipt={'installed':True,'activated':False,'app':'gsd','sourceRevision':SOURCE,'sdkRevision':SDK,'changedFiles':changed,'runtimeManifestSHA256':sha(STAGE/'manifest.json'),'backupReceiptSHA256':sha(STAGE/'backup-receipt.json'),'finishedUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
        write_new(STAGE/'installed.json',receipt);print(json.dumps(receipt))
    elif phase=='verify-migration':
        assert active('gsd-cloud-gateway')=='inactive' and active('gsd-pocketbase')=='active'
        before=json.loads((STAGE/'private-before-dataset.json').read_text())
        after=snapshot(before['columns']);assert before==after,'Existing rows changed during isolated migration'
        with sqlite3.connect(BASE.joinpath('pb_data/data.db').as_uri()+'?mode=ro',uri=True) as db:
            assert 'planned_date' in [x[1] for x in db.execute('pragma table_info(tasks)')]
        runtime_matches(manifest)
        receipt={'passed':True,'originalRowsPreserved':True,'plannedFieldPresent':True,'tables':after['tables'],'runtimeManifestSHA256':sha(STAGE/'manifest.json')}
        write_new(STAGE/'migration-receipt.json',receipt);print(json.dumps(receipt))
    elif phase=='activation':
        assert active('gsd-cloud-gateway')=='active' and active('gsd-pocketbase')=='active'
        migration=json.loads((STAGE/'migration-receipt.json').read_text());assert migration['passed']
        runtime_matches(manifest)
        for url in ['http://127.0.0.1:8095/api/health',ENDPOINT+'/health']:
            with urllib.request.urlopen(url,timeout=15) as r:assert r.status==200
        with urllib.request.urlopen(ENDPOINT+'/.well-known/oauth-authorization-server',timeout=15) as r:
            assert json.load(r)['issuer']==ENDPOINT
        receipt={'app':'gsd','endpoint':ENDPOINT,'activated':True,'sourceRevision':SOURCE,'sdkRevision':SDK,'runtimeManifestSHA256':sha(STAGE/'manifest.json'),'migrationReceiptSHA256':sha(STAGE/'migration-receipt.json'),'backupReceiptSHA256':sha(STAGE/'backup-receipt.json'),'publicHealth':200,'existingRowsPreserved':True,'finishedUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}
        write_new(STAGE/'activation-receipt.json',receipt);print(json.dumps(receipt))
    elif phase=='rollback-runtime':
        assert active('gsd-cloud-gateway')=='inactive' and active('gsd-pocketbase')=='inactive'
        original=json.loads((STAGE/'private-runtime-before.json').read_text())
        for name,m in original.items():
            f=BASE/name
            if m['present']:
                old=STAGE/'private-runtime-before'/name;assert sha(old)==m['sha256']
                replace_file(f,old.read_bytes(),m['mode'],m['uid'],m['gid'])
            elif f.exists():
                assert sha(f)==manifest['files'][name]['sha256'];f.unlink()
        print(json.dumps({'runtimeRestored':True,'databaseReplaced':False,'newOptionalFieldRetained':True}))
    else:raise ValueError('Unknown phase')
if __name__=='__main__':main()
