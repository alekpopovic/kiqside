<?php
declare(strict_types=1);

namespace Kiqside;

final class Client
{
    private string $origin;

    public function __construct(string $origin, private string $token = '')
    {
        if (!preg_match('~\A(https?)://(\[::1\]|[a-zA-Z0-9.-]+)(:\d{1,5})?/?\z~', $origin, $m)
            || ($m[1] === 'http' && !in_array($m[2], ['localhost', '127.0.0.1', '[::1]'], true))
            || preg_match('/[\x00-\x20\x7f]/', $token)) {
            throw new \InvalidArgumentException('Invalid origin or token');
        }
        $this->origin = rtrim($origin, '/');
    }

    private function segment(string $value): string
    {
        if (in_array($value, ['', '.', '..'], true) || strpbrk($value, "/\\") !== false) {
            throw new \InvalidArgumentException('Invalid path segment');
        }
        return rawurlencode($value);
    }

    private function request(string $path, string $method = 'GET', bool $auth = true): mixed
    {
        $headers = ['X-Kiqside-Client: api'];
        if ($auth) {
            if ($this->token === '') {
                throw new \InvalidArgumentException('Missing bearer token');
            }
            $headers[] = 'Authorization: Bearer ' . $this->token;
        }
        $curl = curl_init($this->origin . $path);
        curl_setopt_array($curl, [
            CURLOPT_CUSTOMREQUEST => $method, CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 10, CURLOPT_FOLLOWLOCATION => false, CURLOPT_HTTPHEADER => $headers
        ]);
        $body = curl_exec($curl);
        $status = curl_getinfo($curl, CURLINFO_RESPONSE_CODE);
        if ($body === false || $status < 200 || $status >= 300) {
            throw new \RuntimeException("Kiqside HTTP $status");
        }
        return $path === '/metrics' ? $body : json_decode($body, true, 512, JSON_THROW_ON_ERROR);
    }

    public function health(): array { return $this->request('/health', 'GET', false); }
    public function metrics(): string { return $this->request('/metrics', 'GET', false); }
    public function stats(): array { return $this->request('/stats'); }
    public function openapi(): array { return $this->request('/openapi.json'); }
    public function probe(): array { return $this->request('/jobs', 'POST'); }
    public function job(string $id): mixed { return $this->request('/jobs/' . $this->segment($id)); }
    public function workflow(string $id): array { return $this->request('/workflows/' . $this->segment($id)); }
    public function signal(string $id, string $name): array
    {
        return $this->request('/workflows/' . $this->segment($id) . '/signals/' . $this->segment($name), 'POST');
    }
}
