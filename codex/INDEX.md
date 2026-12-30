# Kiqside · Mapa zadataka
Predložene verzije su orijentiri. Pregled stvarnih zavisnosti nalazi se u koloni Prethodni.

| ID | Cilj | Rad | Tema | Prethodni |
|---|---|---|---|---|
| [K001](prompts/P0/K001.md) | P0 / 8.0 | local | Map the live baseline and branch drift | — |
| [K002](prompts/P0/K002.md) | P0 / 8.0 | local | Establish a reproducible development baseline | K001 |
| [K003](prompts/P0/K003.md) | P0 / 8.0 | local | Prove reservation ownership on all engines | K002 |
| [K004](prompts/P0/K004.md) | P0 / 8.0 | local | Resolve simultaneous retry and quota races | K003 |
| [K005](prompts/P0/K005.md) | P0 / 8.0 | local | Exercise crash windows and downstream effects | K003 |
| [K006](prompts/P0/K006.md) | P0 / 8.0 | local | Qualify workflow recovery and migration compatibility | K004, K005 |
| [K007](prompts/P0/K007.md) | P0 / 8.0 | local | Audit RC5 logs and disk capacity | K002 |
| [K008](prompts/P0/K008.md) | P0 / 8.0 | local | Validate API clients and plugin compatibility | K002 |
| [K009](prompts/P0/K009.md) | P0 / 8.0 | local | Finish dashboard localization and keyboard paths | K002 |
| [K010](prompts/P0/K010.md) | P0 / 8.0 | local | Rehearse production integration without real credentials | K006, K008, K009 |
| [K011](prompts/P0/K011.md) | P0 / 8.0 | local | Specify the direct Ecto.Multi contract | K002 |
| [K012](prompts/P0/K012.md) | P0 / 8.0 | local | Share PostgreSQL submission inside the caller transaction | K011 |
| [K013](prompts/P0/K013.md) | P0 / 8.0 | local | Expose typed single and bulk Multi operations | K012 |
| [K014](prompts/P0/K014.md) | P0 / 8.0 | local | Prove concurrent inserts and commit notifications | K013, K004 |
| [K015](prompts/P0/K015.md) | P0 / 8.0 | local | Ship transactional examples and migration guidance | K014 |
| [K016](prompts/P0/K016.md) | P0 / 8.0 | local | Define an unbiased comparison manifest | K002 |
| [K017](prompts/P0/K017.md) | P0 / 8.0 | local | Build an isolated Kiqside PostgreSQL runner | K016, K013 |
| [K018](prompts/P0/K018.md) | P0 / 8.0 | local | Build the matched Oban OSS runner | K016 |
| [K019](prompts/P0/K019.md) | P0 / 8.0 | local | Prepare a private licensed Pro adapter boundary | K018 |
| [K020](prompts/P0/K020.md) | P0 / 8.0 | local | Pair, randomize and analyze trials | K017, K018, K019 |
| [K021](prompts/P0/K021.md) | P0 / 8.0 | lab | Run dedicated PostgreSQL vs Oban OSS trials | K020, K014 |
| [K022](prompts/P0/K022.md) | P0 / 8.0 | licensed | Run a licensed Pro comparison | K020, K014 |
| [K023](prompts/P0/K023.md) | P0 / 8.0 | local | Profile hot paths and bound regressions | K020, K006 |
| [K024](prompts/P0/K024.md) | P0 / 8.0 | local | Rehearse the release pipeline locally | K007, K010, K015, K023 |
| [K025](prompts/P0/K025.md) | P0 / 8.0 | lab | Validate production-like staging | K024 |
| [K026](prompts/P0/K026.md) | P0 / 8.0 | review | Freeze the stable source revision | K024, K021, K025 |
| [K027](prompts/P0/K027.md) | P0 / 8.0 | lab | Run ten million jobs on the frozen revision | K026 |
| [K028](prompts/P0/K028.md) | P0 / 8.0 | lab | Run one hundred million jobs | K027 |
| [K029](prompts/P0/K029.md) | P0 / 8.0 | lab | Run the seventy-two hour soak | K027 |
| [K030](prompts/P0/K030.md) | P0 / 8.0 | lab | Run seven-day endurance qualification | K029 |
| [K031](prompts/P0/K031.md) | P0 / 8.0 | review | Verify four logs and stage exact tarballs | K028, K030 |
| [K032](prompts/P0/K032.md) | P0 / 8.0 | release | Publish and verify both Hex packages | K031 |
| [K033](prompts/P1/K033.md) | P1 / 8.1 | local | Define remote worker protocol v1 | K008, K014 |
| [K034](prompts/P1/K034.md) | P1 / 8.1 | local | Introduce a safe remote job representation | K033 |
| [K035](prompts/P1/K035.md) | P1 / 8.1 | local | Implement tenant-scoped remote authorization | K033 |
| [K036](prompts/P1/K036.md) | P1 / 8.1 | local | Add durable idempotent enqueue | K034, K035 |
| [K037](prompts/P1/K037.md) | P1 / 8.1 | local | Claim remote leases and renew ownership | K036, K005 |
| [K038](prompts/P1/K038.md) | P1 / 8.1 | local | Commit remote outcomes safely | K037 |
| [K039](prompts/P1/K039.md) | P1 / 8.1 | local | Deliver the host API and conformance service | K038 |
| [K040](prompts/P1/K040.md) | P1 / 8.1 | local | Implement Python workers | K039 |
| [K041](prompts/P1/K041.md) | P1 / 8.1 | local | Implement Go workers | K039 |
| [K042](prompts/P1/K042.md) | P1 / 8.1 | local | Implement Ruby workers | K039 |
| [K043](prompts/P1/K043.md) | P1 / 8.1 | local | Implement TypeScript workers | K039 |
| [K044](prompts/P1/K044.md) | P1 / 8.1 | local | Cross-language failure and compatibility suite | K040, K041, K042, K043 |
| [K045](prompts/P1/K045.md) | P1 / 8.1 | local | Expose worker health and safe canary rollout | K044 |
| [K046](prompts/P1/K046.md) | P1 / 8.2 | local | Specify online tenant lifecycle | K004, K014 |
| [K047](prompts/P1/K047.md) | P1 / 8.2 | local | Build durable versioned tenant catalog | K046 |
| [K048](prompts/P1/K048.md) | P1 / 8.2 | local | Start and drain supervised tenant groups | K047 |
| [K049](prompts/P1/K049.md) | P1 / 8.2 | local | Propagate tenant generations across paths | K048 |
| [K050](prompts/P1/K050.md) | P1 / 8.2 | local | Enforce quotas and fair shared scheduling | K049 |
| [K051](prompts/P1/K051.md) | P1 / 8.2 | local | Add tenant administration and audit | K050, K035 |
| [K052](prompts/P1/K052.md) | P1 / 8.2 | lab | Qualify tenant churn at scale | K051, K044 |
| [K053](prompts/P1/K053.md) | P1 / 8.3 | local | Normalize queue telemetry and age | K003, K008 |
| [K054](prompts/P1/K054.md) | P1 / 8.3 | local | Build a deterministic sizing controller | K053 |
| [K055](prompts/P1/K055.md) | P1 / 8.3 | local | Coordinate local scaling and shared permits | K054, K050 |
| [K056](prompts/P1/K056.md) | P1 / 8.3 | local | Harden existing Helm HPA paths | K054 |
| [K057](prompts/P1/K057.md) | P1 / 8.3 | local | Add repeatable load and cost replay | K055, K056 |
| [K058](prompts/P1/K058.md) | P1 / 8.3 | lab | Validate scale-out and scale-in on Kubernetes | K057, K052 |
| [K059](prompts/P1/K059.md) | P1 / 8.4 | local | Make workflow planning reproducible | K006, K008 |
| [K060](prompts/P1/K060.md) | P1 / 8.4 | local | Make partial replay auditable and safe | K059, K005 |
| [K061](prompts/P1/K061.md) | P1 / 8.4 | local | Extend compensation and durable approvals | K060 |
| [K062](prompts/P1/K062.md) | P1 / 8.4 | local | Expose a workflow incident view | K060, K009 |
| [K063](prompts/P1/K063.md) | P1 / 8.4 | local | Qualify additive minor releases | K061, K062, K045, K051, K057 |
| [K064](prompts/P2/K064.md) | P2 / 9.0 | local | Define regional safety boundaries | K047, K005, K014 |
| [K065](prompts/P2/K065.md) | P2 / 9.0 | local | Implement an executable ownership model | K064 |
| [K066](prompts/P2/K066.md) | P2 / 9.0 | local | Introduce a fenced routing interface | K065, K049 |
| [K067](prompts/P2/K067.md) | P2 / 9.0 | local | Fence PostgreSQL transitions and promotion | K066 |
| [K068](prompts/P2/K068.md) | P2 / 9.0 | local | Constrain Redis regional recovery | K066 |
| [K069](prompts/P2/K069.md) | P2 / 9.0 | local | Reconcile effects and remote receipts | K067, K068, K038 |
| [K070](prompts/P2/K070.md) | P2 / 9.0 | local | Build region-aware backup and restore verification | K069, K061 |
| [K071](prompts/P2/K071.md) | P2 / 9.0 | local | Implement planned switchover and failback | K070, K055 |
| [K072](prompts/P2/K072.md) | P2 / 9.0 | local | Expose a read-only regional operations view | K071, K051, K062 |
| [K073](prompts/P2/K073.md) | P2 / 9.0 | lab | Run two-region disaster recovery game days | K071, K072, K058 |
| [K074](prompts/P2/K074.md) | P2 / 9.0 | local | Package operator and adopter journeys | K063, K072 |
| [K075](prompts/P2/K075.md) | P2 / 9.0 | review | Assess release readiness with independent evidence | K074, K052, K058, K073, K032 |
| [K076](prompts/P2/K076.md) | P2 / 9.0 | licensed | Decide which comparisons are defensible | K075, K022 |
