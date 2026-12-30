#!/usr/bin/env python3
"""Compare one fixed PostgreSQL workload against one baseline, using paired ratios."""
import argparse, hashlib, json, math, pathlib, random, statistics, sys
FIELDS='pair order seed engine version revision config_sha256 plan_sha256 workload postgres hardware workers producers pool batch payload_bytes offered_rps durability completion warmup_s jobs committed distinct_ids lost duplicate_effects elapsed_s p95_ms p99_ms cpu_s peak_mib wal_bytes synthetic'.split()
MATCH='plan_sha256 workload postgres hardware workers producers pool batch payload_bytes offered_rps durability completion warmup_s jobs synthetic'.split()
METRICS=['throughput','p95_ms','p99_ms','cpu_per_job','peak_mib','wal_per_job']
def check(test,detail):
    if not test:raise ValueError(detail)
def interval(vals):
    rng=random.Random(4701)
    med=statistics.median
    dist=sorted(med(rng.choices(vals,k=len(vals))) for _ in range(10000))
    return dict(median=med(vals),low=dist[249],high=dist[9749])
def compare(rows):
    check(rows,'No rows')
    groups={}
    stable={}
    for n,r in enumerate(rows,1):
        check(isinstance(r,dict) and set(r)==set(FIELDS),f'Row {n} must have exactly the specified fields')
        for k in 'pair seed engine version revision config_sha256 plan_sha256 workload postgres hardware durability completion'.split():
            check(isinstance(r[k],str) and r[k].strip(),f'Invalid {k} in row {n}')
        for k in ('config_sha256','plan_sha256'):
            check(len(r[k])==64 and all(x in '0123456789abcdef' for x in r[k]),'Bad digest '+k)
        check(type(r['synthetic']) is bool,'Missing synthetic flag')
        check(r['completion']=='committed-terminal' and r['durability']=='fsync-on-sync-on','Use committed durable comparison profile')
        for k in 'order workers producers pool batch payload_bytes offered_rps warmup_s jobs committed distinct_ids lost duplicate_effects wal_bytes'.split():
            check(type(r[k]) is int and r[k]>=0,'Invalid '+k)
        for k in 'workers producers pool batch payload_bytes jobs warmup_s elapsed_s p95_ms p99_ms cpu_s peak_mib wal_bytes'.split():
            check(type(r[k]) in (float,int) and math.isfinite(r[k]) and r[k]>0,'Nonpositive or invalid '+k)
        check(r['p95_ms']<=r['p99_ms'] and r['order'] in (1,2),'Invalid tail or run order')
        check(all(r[k]==rows[0][k] for k in MATCH),'Different workload, hardware or protocol')
        check(r['jobs']==r['committed']==r['distinct_ids'] and not r['lost'] and not r['duplicate_effects'],'Correctness violation, exclude no failed runs')
        engine=r['engine']
        check(engine in ('kiqside','oban-oss','oban-pro'),'Unknown engine')
        config=[r[k] for k in ('version','revision','config_sha256')]
        check(stable.setdefault(engine,config)==config,'Version or config drift')
        group=groups.setdefault(r['pair'],{})
        check(engine not in group,'Duplicate engine for pair')
        group[engine]=dict(r,throughput=r['committed']/r['elapsed_s'],cpu_per_job=r['cpu_s']/r['jobs'],wal_per_job=r['wal_bytes']/r['jobs'])
    check('kiqside' in stable and len(stable)==2,'One baseline required')
    other=next(k for k in stable if k!='kiqside')
    seeds=set()
    a_first=0
    ratios={k:[] for k in METRICS}
    for g in groups.values():
        check(set(g)==set(stable),'Incomplete pair')
        a,b=g['kiqside'],g[other]
        check(a['seed']==b['seed'] and a['seed'] not in seeds,'Mismatched or repeated seed')
        seeds.add(a['seed'])
        check(a['order']!=b['order'],'Need distinct execution order')
        a_first+=a['order']==1
        for k in METRICS:ratios[k].append(a[k]/b[k])
    N=len(groups)
    check(abs(N-2*a_first)<=1,'Balance AB and BA trials')
    result={k:interval(v) for k,v in ratios.items()}
    gates={'paired_runs':N>=12,'real_measurements':not rows[0]['synthetic'],
           'throughput':result['throughput']['low']>1.10 if rows[0]['offered_rps']==0 else result['throughput']['low']>=.98,
           'p95':result['p95_ms']['high']<(.90 if rows[0]['offered_rps']>0 else 1.05),
           'p99':result['p99_ms']['high']<=1.05,
           'resource_budget':all(result[k]['high']<=1.10 for k in ['cpu_per_job','wal_per_job','peak_mib'])}
    return {'matched':{k:rows[0][k] for k in MATCH},'engines':stable,'baseline':other,'pairs':N,'kiqside_first':a_first,
            'paired_ratio_95pct':result,'checks':gates,'candidate_for_review':all(gates.values()),
            'note':'Advisory result for one workload. Review raw artifacts, comparability and disclosure rights.'}
if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('input',type=pathlib.Path)
    try:
        data=parser.parse_args().input.read_bytes()
        result=compare([json.loads(l) for l in data.splitlines() if l.strip()])
        result['input_sha256']=hashlib.sha256(data).hexdigest()
        print(json.dumps(result,indent=2,allow_nan=False))
    except (OSError,ValueError,KeyError,TypeError,OverflowError) as e:sys.exit('Rejected: '+str(e))
