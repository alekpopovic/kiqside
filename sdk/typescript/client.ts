// Requires a fetch implementation (Node 20+). Keep tokens on the server.
export interface Stats {
  active: number;
  outstanding: number;
  scheduled: number;
  dead: number;
  queues: Array<{ name: string; size: number; paused: boolean; head_age: number }>;
}

function segment(value: string): string {
  if (!value || /^\.{1,2}$|[/\\]/.test(value)) throw new Error('Invalid path segment');
  return encodeURIComponent(value);
}

export class Client {
  private readonly origin: string;
  constructor(origin: string, private readonly token?: string) {
    const url = new URL(origin);
    const local = url.protocol === 'http:' && ['localhost','127.0.0.1','[::1]'].includes(url.hostname);
    if ((!local && url.protocol !== 'https:') || url.pathname !== '/' ||
        url.username || url.password || url.search || url.hash) throw new Error('Invalid origin');
    this.origin = url.origin;
  }

  private async request<T>(path: string, method = 'GET', authenticated = true): Promise<T> {
    const headers = new Headers({'X-Kiqside-Client':'api'});
    if (authenticated) {
      if (!this.token) throw new Error('Missing token');
      headers.set('Authorization', 'Bearer '+this.token);
    }
    const response = await fetch(this.origin + path, {
      method, headers, redirect:'error', signal:AbortSignal.timeout(10000)
    });
    if (!response.ok) throw new Error('Kiqside HTTP '+response.status);
    return path === '/metrics' ? await response.text() as T : await response.json() as T;
  }

  openapi() { return this.request<{openapi:string,info:{version:string},paths:Record<string,unknown>}>("/openapi.json"); }
  health() { return this.request<{status: string}>('/health','GET',false); }
  metrics() { return this.request<string>('/metrics','GET',false); }
  stats() { return this.request<Stats>('/stats'); }
  probe() { return this.request<{id:string}>('/jobs','POST'); }
  job(id: string) { return this.request<unknown>('/jobs/'+segment(id)); }
  workflow(id: string) { return this.request<unknown>('/workflows/'+segment(id)); }
  signal(id: string, name: string) {
    return this.request<{status:string}>('/workflows/'+segment(id)+'/signals/'+segment(name),'POST');
  }
}
