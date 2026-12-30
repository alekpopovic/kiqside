"""Generate labeled synthetic input for tooling tests only."""
import json
for i in range(12):
    for j,engine in enumerate(('kiqside','oban-oss')):
        print(json.dumps(dict(pair=f'fixture-{i}',order=1+(i+j)%2,seed=f'seed-{i}',engine=engine,version='fixture',
        revision='example',config_sha256='a'*64,plan_sha256='b'*64,workload='example-only',postgres='fixture',
        hardware='simulated',workers=32,producers=4,pool=12,batch=250,payload_bytes=256,offered_rps=0,
        durability='fsync-on-sync-on',completion='committed-terminal',warmup_s=60,jobs=10000,committed=10000,
        distinct_ids=10000,lost=0,duplicate_effects=0,elapsed_s=10+j*2,p95_ms=4+j,p99_ms=7+j,cpu_s=3,
        peak_mib=96,wal_bytes=20480000,synthetic=True)))
