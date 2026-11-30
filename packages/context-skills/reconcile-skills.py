"""Reconcile context skills against checked input revisions and an owned preimage.

A release may enroll observed hand-cut preimages by pinning the digest of
an operator-approved receipt to the prior ownership and exact next cohort.
The drift must match the receipt exactly; the ownership file is not reset.
"""
import argparse, fcntl, hashlib, json, os, re, stat, subprocess, tarfile, tempfile
from pathlib import Path
if not __debug__:
 raise RuntimeError('reconciler requires preimage and ownership checks')
p=argparse.ArgumentParser()
p.add_argument('configuration',type=Path)
p.add_argument('--preflight',action='store_true')
args=p.parse_args()
cfg=json.loads(args.configuration.read_text())
root=Path(cfg['output'])
owned=Path(cfg['ownership'])
surfaces=tuple(map(Path,cfg['surfaces']))
active={Path(p) for p in ('.agents/skills','.claude/skills','.opencode/skills','.pi/skills')}
retired=Path('.codex/skills')
assert set(surfaces)==active and len(surfaces)==len(active)
managed=(*surfaces,retired)
uid=os.getuid()
digest=lambda data:hashlib.sha256(data).hexdigest()
def check_dir(p):
 s=p.lstat()
 assert stat.S_ISDIR(s.st_mode) and s.st_uid==uid,p
 return s
def info(p):
 st=p.lstat()
 assert stat.S_ISREG(st.st_mode) and st.st_uid==uid,p
 b=p.read_bytes()
 return [stat.S_IMODE(st.st_mode),digest(b)]
def paths(at):
 out={}
 for p in managed:
  q=at/p
  if not os.path.lexists(q): continue
  check_dir(q.parent)
  check_dir(q)
  for r in q.rglob('*'):
   s=r.lstat()
   if stat.S_ISDIR(s.st_mode):
    check_dir(r)
    continue
   name=str(r.relative_to(at))
   assert name not in out
   out[name]=info(r)
 return out
def atomic(path,data,mode,replace):
 fd,n=tempfile.mkstemp(prefix='.'+path.name+'.',dir=path.parent)
 try:
  with os.fdopen(fd,'wb') as out:
   os.fchmod(out.fileno(),mode)
   out.write(data)
   out.flush()
   os.fsync(out.fileno())
  if replace:os.replace(n,path)
  else:os.link(n,path,follow_symlinks=False)
 finally:
  if os.path.lexists(n):os.unlink(n)
def authorize(changed):
 if not cfg.get('orchestrate'):return
 s=subprocess.check_output([cfg['orchestrate'],'Observe.Locks'],text=True,timeout=12)
 assert s.startswith('Observed.Locks.[')
 heard=set()
 for lock,owner,paths in re.findall(r'\{ (\d+) \S+ (\S+) \[ ([^\]]*) \] ',s):
  heard.add(lock)
  if owner==cfg['executor']:continue
  for n in changed:
   a=root/n
   for b in map(Path,paths.split()):
    assert not (a==b or a in b.parents or b in a.parents),(a,lock,owner)
 assert set(cfg['operatorLocks'])<=heard
def open_output(file):
 rel=file.relative_to(root)
 assert len(rel.parts)>2 and Path(*rel.parts[:2]) in surfaces
 check_dir(root)
 for i in range(1,len(rel.parts)):
  parent=root/Path(*rel.parts[:i])
  if not parent.exists() and not parent.is_symlink():
   parent.mkdir(0o755)
  check_dir(parent)
lock=Path(cfg['lock'])
with lock.open('r') as key:
 assert stat.S_ISREG(os.fstat(key.fileno()).st_mode) and os.fstat(key.fileno()).st_uid==uid
 fcntl.flock(key,fcntl.LOCK_EX)
 assert key.fileno()>=0
 check_dir(root)
 info(owned)
 receipt_bytes=owned.read_bytes()
 owned_sha=digest(receipt_bytes)
 old=json.loads(receipt_bytes)
 for k in old:
  path=Path(k)
  assert len(path.parts)>2 and '..' not in path.parts and Path(*path.parts[:2]) in managed
 inputs=[]
 for entry in cfg['sources']:
  src=Path(entry['repository']); ref=entry['ref']
  assert ref.startswith('refs/') and '..' not in ref
  rev=subprocess.check_output([cfg['git'],'-C',str(src),'rev-parse','--verify',ref+'^{commit}'],text=True,timeout=8).strip()
  assert re.fullmatch('[0-9a-f]{40}',rev)
  inputs.append((entry,src,ref,rev))
 with tempfile.TemporaryDirectory(prefix='managed-skills-') as work:
  work=Path(work); out=work/'out'; out.mkdir()
  cmd=[cfg['babashka'],cfg['generator'],str(out)]
  for entry,src,ref,rev in inputs:
   dest=work/entry['name']; dest.mkdir()
   with (work/'tree.tar').open('wb') as f:
    subprocess.run([cfg['git'],'-C',str(src),'archive',rev],stdout=f,check=True,timeout=30)
   with tarfile.open(work/'tree.tar') as arch:
    arch.extractall(dest,filter='data')
   cmd.append(f'{dest}={rev}')
  subprocess.run(cmd,check=True,timeout=45,umask=0o022)
  new=paths(out)
  cur=paths(root)
  assert not any(Path(k).is_relative_to(retired) for k in new),'retired Codex output'
  drift={k:cur.get(k) for k in old if cur.get(k)!=old[k]}
  if drift:
   migration=cfg.get('preimageMigration')
   assert migration,'owned preimage drift'
   receipt=Path(migration['receipt']).read_bytes()
   assert digest(receipt)==migration['sha256'],'preimage receipt changed'
   accepted=json.loads(receipt)
   assert accepted['ownershipSHA']==owned_sha,'preimage receipt names another ownership'
   assert accepted['inputs']=={e['name']:rev for e,_,_,rev in inputs},'preimage receipt names another cohort'
   assert accepted['drift']==drift,'owned preimage drift exceeds receipt'
  foreign=cur.keys()-old.keys()
  assert not (foreign&new.keys()),'generated destination owned by another writer'
  preimage={k:cur[k] for k in old if k in cur}
  changed=sorted(k for k in preimage.keys()|new.keys() if preimage.get(k)!=new.get(k))
  allowed_once=cfg.get('initialExpected')
  if allowed_once and owned_sha==cfg['initialOwnershipSHA']:
   expected=json.loads(Path(allowed_once).read_text())
   for entry,src,ref,rev in inputs:assert rev==expected['inputs'][entry['name']]
   assert changed==expected['changed']
  authorize(changed)
  for entry,src,ref,rev in inputs:
   got=subprocess.check_output([cfg['git'],'-C',str(src),'rev-parse','--verify',ref+'^{commit}'],text=True,timeout=8).strip()
   assert got==rev,'source reference advanced during projection'
  if not args.preflight:
   for k in changed:
    f=root/k
    if k not in new:
     assert info(f)==preimage[k]
     f.unlink()
     # Preserve any unowned files or directories.
     try:f.parent.rmdir()
     except OSError:pass
    elif k not in preimage:
     open_output(f)
     assert not os.path.lexists(f)
     atomic(f,(out/k).read_bytes(),new[k][0],False)
    else:
     open_output(f)
     assert info(f)==preimage[k]
     atomic(f,(out/k).read_bytes(),new[k][0],True)
   # The old root may still contain unrelated files. Never remove them.
   q=root/retired
   if q.is_dir():
    try:q.rmdir()
    except OSError:pass
   got=paths(root)
   assert all(got.get(k)==v for k,v in new.items())
   assert not ((old.keys()-new.keys())&got.keys())
   assert all(got.get(k)==cur[k] for k in foreign)
   if old!=new:
    data=(json.dumps(new,indent=2,sort_keys=True)+'\n').encode()
    atomic(owned,data,0o600,True)
  print(json.dumps(dict(source_refs={e['name']:r for e,_,_,r in inputs},
   added=len(new.keys()-preimage.keys()),removed=len(preimage.keys()-new.keys()),
   modified=len(changed)-len(new.keys()-preimage.keys())-len(preimage.keys()-new.keys()),foreign=len(foreign),
   applied=not args.preflight),sort_keys=True))
