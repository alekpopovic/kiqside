"""Synchronous Kiqside host client for Python 3.10+. No external dependencies."""
import http.client
import json
from urllib.parse import quote, urlsplit


def segment(value: str) -> str:
    if not value or value in (".", "..") or "/" in value or "\\" in value:
        raise ValueError("Invalid path segment")
    return quote(value, safe="")


class Client:
    def __init__(self, origin: str, token: str = "", timeout: float = 10):
        base = urlsplit(origin)
        if not base.hostname or base.username is not None or base.path not in ("", "/") or base.query or base.fragment:
            raise ValueError("Expected an origin without credentials")
        if base.scheme == "https":
            self.transport = http.client.HTTPSConnection
        elif base.scheme == "http" and base.hostname in ("127.0.0.1", "::1", "localhost"):
            self.transport = http.client.HTTPConnection
        else:
            raise ValueError("Use HTTPS or loopback")
        self.base, self.token, self.timeout = base, token, timeout

    def _request(self, method, path, protected=True):
        headers = {"X-Kiqside-Client": "api"}
        if protected:
            if not self.token:
                raise ValueError("Missing token")
            headers["Authorization"] = "Bearer " + self.token
        conn = self.transport(self.base.hostname, self.base.port, timeout=self.timeout)
        try:
            conn.request(method, path, headers=headers)
            response = conn.getresponse()
            if not 200 <= response.status < 300:
                raise RuntimeError(f"Kiqside HTTP {response.status}")
            data = response.read()
            return json.loads(data) if response.headers.get_content_type() == "application/json" else data.decode()
        finally:
            conn.close()

    def health(self):
        return self._request("GET", "/health", False)

    def metrics(self):
        return self._request("GET", "/metrics", False)

    def stats(self):
        return self._request("GET", "/stats")

    def probe(self):
        return self._request("POST", "/jobs")

    def job(self, job_id):
        return self._request("GET", "/jobs/" + segment(job_id))

    def workflow(self, workflow_id):
        return self._request("GET", "/workflows/" + segment(workflow_id))

    def signal(self, workflow_id, name):
        return self._request("POST", "/workflows/" + segment(workflow_id) + "/signals/" + segment(name))

    def openapi(self):
        """Read the contract from the connected host."""
        return self._request("GET", "/openapi.json")
