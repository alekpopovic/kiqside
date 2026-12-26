# Host API clients

Choose the source for your server application. The clients implement the seven routes in the [OpenAPI document](../docs/openapi.json). Keep credentials on the server. Supply an HTTPS origin or use loopback during development. Redirects fail and requests time out after ten seconds by default.

| Method | Result | Authorization |
| --- | --- | --- |
| health, metrics | Health JSON or Prometheus text | Public |
| stats, job, workflow | Queue totals, a job or a workflow by ID | Read access |
| probe, signal | Submit a probe or signal a workflow step | Write access |

## Python

Copy [kiqside.py](python/kiqside.py) onto your Python 3.10+ import path.

```python
import os
from kiqside import Client

api = Client("http://localhost:4000", os.environ["KIQSIDE_TOKEN"])
print(api.stats())
```

## Go

Use Go 1.22+ and import `github.com/alekpopovic/kiqside/sdk/go` as `kiqside`. To work from a checkout, use a local module replacement pointing at the [Go module](go). Methods accept a context and return response bytes and an error.

```go
api, err := kiqside.New("http://localhost:4000", os.Getenv("KIQSIDE_TOKEN"))
if err != nil { return err }
data, err := api.Stats(ctx)
if err != nil { return err }
fmt.Println(string(data))
```

## TypeScript

Copy [client.ts](typescript/client.ts) into a Node 20+ project with fetch types enabled.

```ts
import { Client } from './client'
const api = new Client('http://localhost:4000', process.env.KIQSIDE_TOKEN)
console.log((await api.stats()).queues)
```

For plain JavaScript, download the [generated ES module](../docs/kiqside.mjs). Run `bash scripts/check-sdk.sh` at the repository root to test Python, Go and TypeScript without a live host.
