#!/usr/bin/env python3
"""Kiqside continuation pack. One explicit action per invocation. Python 3.10+."""
import argparse, collections, datetime, fcntl, hashlib, json, os, pathlib, re, shutil, subprocess, sys, tempfile
P=pathlib.Path(__file__).resolve().parent
M=json.loads((P/'plan.json').read_text())
T={t['id']:t for t in M['tasks']}
W=P/'work'
PROGRESS=P/'progress.json'
BOARD=W/'Kiqside-Board.html'
def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()
def need(c,msg):
    if not c: raise ValueError(msg)
def put(path,data):
    path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',dir=path.parent,delete=False) as f:
        f.write(data if isinstance(data,str) else json.dumps(data,indent=2,ensure_ascii=False)+'\n')
        temp=f.name
    os.replace(temp,path)
def read(path):
    return json.loads(path.read_text(encoding='utf-8'))
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def state():
    return read(PROGRESS)
def private_reason(i):
    path=W/'blockers'/(i+'.txt')
    return path.read_text().strip() if path.exists() else 'See the task handoff'
def persist(s):
    validate(s)
    put(PROGRESS,s)
    board(s)
def status(s,i):
    return s['items'].get(i,{}).get('status','pending')
def waiting(s,i):
    return [d for d in T[i]['deps'] if status(s,d)!='done']
def label(s,i):
    v=status(s,i)
    return ('waiting' if waiting(s,i) else 'ready') if v=='pending' else v
def validate(s):
    need(set(s)=={'pack','items'},'Unexpected progress fields')
    need(set(s)=={'pack','items'},'Unexpected progress fields')
    need(len(T)==len(M['tasks']) and s['pack']==M['pack'],'Invalid manifest or tracker version')
    seen=set()
    for i,t in T.items():
        need(t['id']==i and set(t['deps'])<=seen,'Check task order and DAG at '+i)
        for p in [t['prompt'],t['spec']]:
            need((P/p).is_file(),p+' missing')
        seen.add(i)
    for i,x in s['items'].items():
        need(i in T and x['status'] in ('done','blocked','active'),'Invalid state '+i)
        if x['status']!='blocked': need(not waiting(s,i),'Unmet prerequisite for '+i)
        fields={'status'}
        if x['status']=='done':
            fields.update(('revision','digest'))
            need(re.fullmatch('[0-9a-f]{40}',x['revision']),'Invalid revision for '+i)
            need(re.fullmatch('[0-9a-f]{64}',x['digest']),'Invalid digest for '+i)
            if 'K027'<=i<='K032':
                fields.add('logs')
                modes=['volume','stress','soak','week']
                expected=modes if i>='K031' else [modes[int(i[1:])-27]]
                need(set(x['logs'])=={m+'.log' for m in expected} and
                     all(re.fullmatch('[0-9a-f]{64}',v) for v in x['logs'].values()),'Invalid log digests for '+i)
            path=W/'accepted'/i/(x['digest']+'.json')
            if path.exists():
                need(x['digest']==sha(path),'Changed evidence for '+i)
        need(set(x)==fields,'Unexpected progress data for '+i)
def show(s,i):
    t=T[i]
    print(f"{i}  {t['priority']}  {label(s,i):8}  {t['mode']:9} {t['title']}",end='')
    if waiting(s,i): print('  ← '+', '.join(waiting(s,i)),end='')
    if status(s,i)=='blocked': print('  '+private_reason(i),end='')
    print()
def choose(s):
    for q in ('active','ready'):
        for i,t in T.items():
            if t['mode']=='local' and label(s,i)==q:return i
    return None
def brief(i):
    t=T[i]
    return '\n\n'.join((P/k).read_text() for k in ('RULES.md',t['spec'],t['prompt']))
def board(s):
    rows=[]
    for i,t in T.items():
        rows.append({**t,'state':label(s,i),'text':brief(i),'reason':private_reason(i) if status(s,i)=='blocked' else ''})
    raw=json.dumps(rows,ensure_ascii=False).replace('<',r'\u003c').replace('&',r'\u0026')
    put(BOARD,(P/'templates'/'board.html').read_text().replace('__ROWS__',raw))
def record(s,i,v,**extra):
    s['items'][i]={'status':v,**extra}
    persist(s)
def start(s,i):
    need(label(s,i) in ['ready','active'],'Task unavailable. Check status, prerequisites or unblock it.')
    path=W/'drafts'/(i+'.json')
    if not path.exists():
        put(path,{'task':i,'revision':'','summary':'','checks':[{'command':'','observed':''}],'artifacts':[],
                  'remaining_risks':'','reviewer':'','accepted':False})
    if label(s,i)!='active': record(s,i,'active')
    print('Evidence draft:',path,file=sys.stderr)
def git(repo,*args):
    return subprocess.check_output(['git','-C',str(repo),*args],text=True).strip()
def checkout(raw):
    root=pathlib.Path(raw).expanduser().resolve() if raw else P.parent
    need((root/'lib/kiqside.ex').is_file() and (root/'mix.exs').is_file() and
         'Kiqside.MixProject' in (root/'mix.exs').read_text(),'Expected a Kiqside checkout')
    need(pathlib.Path(git(root,'rev-parse','--show-toplevel')).resolve()==root,'Use the repository root')
    return root
def check_headers(files,rev):
    for path in files:
        with path.open('rb') as f:
            header=f.readline(256)
        expected=('Revision '+rev+' · '+path.stem+'\n').encode()
        need(path.name in ('volume.log','stress.log','soak.log','week.log') and header==expected,'Unexpected mode or revision in '+path.name)
def complete(s,i,a):
    need(label(s,i)=='active','Start task first')
    e=read(W/'drafts'/(i+'.json'))
    def filled(x):
        return isinstance(x,str) and x.strip().lower() not in ('','todo','tbd','pending','...')
    need(e.get('task')==i and e.get('accepted') is True,'Review the correct draft and explicitly accept it')
    need(all(filled(e.get(k)) for k in ['summary','remaining_risks','reviewer']),'Missing summary, reviewer or residual risks')
    need(e.get('checks') and all(filled(c.get('command')) and filled(c.get('observed')) for c in e['checks']),'Provide commands and observations')
    need(isinstance(e.get('artifacts'),list) and e['artifacts'] and all(filled(x) for x in e['artifacts']),'Add at least one non-secret evidence reference')
    rev=e.get('revision','')
    need(re.fullmatch('[0-9a-f]{40}',rev),'Use full 40-character source revision')
    if 'K026'<=i<='K032':
        root=checkout(a.repo)
        need(not P.is_relative_to(root),'Pass --repo with a separate clean release worktree')
        need(git(root,'rev-parse','HEAD')==rev and not git(root,'status','--porcelain'),'Frozen revision must be checked out clean')
        if i!='K026':need(s['items']['K026']['revision']==rev,'Frozen SHA differs. Reopen K026.')
        modes={'K027':'volume','K028':'stress','K029':'soak','K030':'week'}
        if i in modes or i in ['K031','K032']:
            need(a.logs,'Provide --logs DIR with the native evidence')
            group=[modes[i]] if i in modes else list(modes.values())
            files=[pathlib.Path(a.logs).resolve()/(k+'.log') for k in group]
            check_headers(files,rev)
            cmd=[sys.executable,'scripts/endurance-report.py','--revision',rev]
            subprocess.run(cmd+(['--release'] if len(files)>1 else [])+list(map(str,files)),cwd=root,check=True)
            e['logs']={f.name:sha(f) for f in files}
            if len(files)>1:
                for prev,m in modes.items():
                    need(s['items'][prev]['logs'][m+'.log']==e['logs'][m+'.log'],'Changed log '+m)
    data=json.dumps(e,indent=2,ensure_ascii=False)+'\n'
    digest=hashlib.sha256(data.encode()).hexdigest()
    put(W/'accepted'/i/(digest+'.json'),data)
    extra={'logs':e['logs']} if 'K027'<=i<='K032' else {}
    record(s,i,'done',revision=rev,digest=digest,**extra)
    (W/'drafts'/(i+'.json')).unlink(missing_ok=True)
    print('Accepted',i)
def main(a):
    act=a.command
    if act=='verify':
        for row in (P/'SHA256SUMS').read_text().splitlines():
            h,n=row.split('  ',1)
            need(sha(P/n)==h,'Changed pack file '+n)
    s=state()
    validate(s)
    if act=='verify':
        print('Verified immutable files, dependency order, accepted evidence digests and',len(T),'tasks')
        return
    if act=='board':
        board(s)
        print(BOARD)
        return
    if act=='status':
        ids=[i for i,t in T.items() if not a.priority or a.priority==t['priority']]
        print(dict(collections.Counter(label(s,i) for i in ids)))
        for i in ids:
            if a.all or label(s,i) in ('active','ready','blocked'): show(s,i)
        return
    if act=='doctor':
        root=checkout(a.repo)
        print('Repository:',root,'HEAD:',git(root,'rev-parse','HEAD'),'baseline:',M['base'])
        print('Changed paths:',len(git(root,'status','--porcelain').splitlines()))
        missing=sorted({k for t in T.values() for k in t['paths'] if not (root/k).is_file()})
        print('Re-map:',missing)
        for exe in 'git codex mix elixir docker psql redis-server helm kubectl go ruby node'.split():
            print(exe,shutil.which(exe) or 'not found')
        return
    i=a.id
    if act in ('next','prompt','run','start') and not i:i=choose(s)
    need(i in T,'Specify a valid ID. If no local work is ready, check status.')
    t=T[i]
    if act=='next':show(s,i)
    elif act=='prompt':print(brief(i))
    elif act=='start':start(s,i)
    elif act=='block':
        need(label(s,i) in ('ready','active') and a.reason and a.reason.strip(),'Need a ready or active task and --reason')
        put(W/'blockers'/(i+'.txt'),a.reason.strip())
        record(s,i,'blocked')
    elif act=='unblock':
        need(label(s,i)=='blocked','Expected blocked')
        record(s,i,'active')
    elif act=='done':complete(s,i,a)
    elif act=='reopen':
        need(label(s,i)=='done' and a.reason and a.reason.strip(),'Need a completed task and --reason')
        affected={i}
        for k,row in T.items():
            if set(row['deps']) & affected:affected.add(k)
        changed=sorted(affected & set(s['items']))
        print('Reset:',*changed)
        if not a.confirm: print('Preview. Add --confirm to retain a snapshot and reopen.');return
        destination=W/'archive'/now().replace(':','-')
        put(destination/'before.json',s)
        put(destination/'reason.txt',a.reason.strip())
        for k in changed:
            s['items'].pop(k)
            draft=W/'drafts'/(k+'.json')
            if draft.exists():
                put(destination/'drafts'/draft.name,read(draft))
                draft.unlink()
        persist(s)
    elif act=='run':
        need(t['mode']=='local','Manual, licensed, release and lab tasks are excluded from Codex exec')
        need(label(s,i) in ['ready','active'],'Task is not ready')
        root=checkout(a.repo)
        effort=a.effort or t['effort']
        cmd=['codex','exec','-C',str(root),'--sandbox','workspace-write','-c',f'model_reasoning_effort="{effort}"','-']
        print(i,cmd,flush=True)
        if not a.execute:print('Preview. Add --execute for a single Codex invocation.');return
        need(shutil.which('codex'),'Install Codex CLI or use prompt')
        changes=git(root,'status','--porcelain','--', '.',
                    *([':(exclude)codex/progress.json'] if root==P.parent else []))
        need(not changes,'Use a clean checkout or use prompt interactively with ongoing work')
        start(s,i)
        subprocess.run(cmd,input=brief(i),text=True,cwd=root,check=True)
        print('Review diff and evidence. No automatic completion.')
if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command',choices='verify doctor next prompt start block unblock status done reopen board run'.split())
    parser.add_argument('id',nargs='?')
    for k in ('repo','reason','logs'):parser.add_argument('--'+k)
    parser.add_argument('--priority',choices=['P0','P1','P2'])
    parser.add_argument('--effort',choices=['medium','high','xhigh'])
    for k in ('execute','confirm','all'):parser.add_argument('--'+k,action='store_true')
    try:
        with open(P/'kiq.py','rb') as lock:
            args=parser.parse_args()
            if args.command in ('start','run','done','reopen','block','unblock','board'):
                fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            main(args)
    except (OSError,ValueError,TypeError,KeyError,AttributeError,subprocess.CalledProcessError) as err:
        sys.exit('Stopped: '+str(err))
