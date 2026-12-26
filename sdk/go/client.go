// Package kiqside provides a synchronous client for the Kiqside host API.
package kiqside

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

type Client struct {
	origin, token string
	httpClient    *http.Client
}

func New(origin, token string) (*Client, error) {
	u, err := url.Parse(origin)
	if err != nil || u.Hostname() == "" || u.User != nil || (u.Path != "" && u.Path != "/") || u.RawQuery != "" || u.Fragment != "" {
		return nil, fmt.Errorf("invalid origin")
	}
	local := u.Hostname() == "localhost" || u.Hostname() == "127.0.0.1" || u.Hostname() == "::1"
	if u.Scheme != "https" && !(u.Scheme == "http" && local) {
		return nil, fmt.Errorf("use HTTPS or loopback")
	}
	return &Client{u.Scheme + "://" + u.Host, token, &http.Client{Timeout: 10 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}, nil
}
func (c *Client) request(ctx context.Context, method string, auth bool, parts ...string) ([]byte, error) {
	path := c.origin
	for _, s := range parts {
		if s == "" || s == "." || s == ".." || strings.ContainsAny(s, "/\\") {
			return nil, fmt.Errorf("invalid path segment")
		}
		path += "/" + url.PathEscape(s)
	}
	req, err := http.NewRequestWithContext(ctx, method, path, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("X-Kiqside-Client", "api")
	if auth {
		if c.token == "" {
			return nil, fmt.Errorf("missing token")
		}
		req.Header.Set("Authorization", "Bearer "+c.token)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("Kiqside HTTP %d", resp.StatusCode)
	}
	return io.ReadAll(resp.Body)
}
func (c *Client) Health(ctx context.Context) ([]byte, error) {
	return c.request(ctx, "GET", false, "health")
}
func (c *Client) Metrics(ctx context.Context) ([]byte, error) {
	return c.request(ctx, "GET", false, "metrics")
}
func (c *Client) Stats(ctx context.Context) ([]byte, error) {
	return c.request(ctx, "GET", true, "stats")
}
func (c *Client) Probe(ctx context.Context) ([]byte, error) {
	return c.request(ctx, "POST", true, "jobs")
}
func (c *Client) Job(ctx context.Context, id string) ([]byte, error) {
	return c.request(ctx, "GET", true, "jobs", id)
}
func (c *Client) Workflow(ctx context.Context, id string) ([]byte, error) {
	return c.request(ctx, "GET", true, "workflows", id)
}
func (c *Client) Signal(ctx context.Context, id, name string) ([]byte, error) {
	return c.request(ctx, "POST", true, "workflows", id, "signals", name)
}

// OpenAPI returns the server contract, including the current host version.
func (c *Client) OpenAPI(ctx context.Context) ([]byte, error) {
	return c.request(ctx, "GET", true, "openapi.json")
}
