package kiqside

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestSignal(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/health" {
			if r.Header.Get("Authorization") != "" {
				t.Error("public credential")
			}
			http.Redirect(w, r, "/other", 302)
			return
		}
		if r.URL.EscapedPath() != "/workflows/a%20b/signals/go" || r.Method != "POST" || r.Header.Get("Authorization") != "Bearer fixture" {
			t.Error("bad request")
		}
	}))
	defer server.Close()
	ctx := context.Background()
	c, err := New(server.URL, "fixture")
	if err != nil {
		t.Fatal(err)
	}
	if _, err = c.Signal(ctx, "a b", "go"); err != nil {
		t.Fatal(err)
	}
	if _, err = c.Health(ctx); err == nil {
		t.Error("followed redirect")
	}
	if _, err = c.Job(ctx, ".."); err == nil {
		t.Error("accepted invalid id")
	}
	if _, err = New("http://example.org", ""); err == nil {
		t.Error("accepted plaintext")
	}
}

func TestOpenAPI(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/openapi.json" || r.Header.Get("Authorization") != "Bearer fixture" {
			t.Error("incorrect contract request")
		}
	}))
	defer server.Close()
	c, err := New(server.URL, "fixture")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := c.OpenAPI(context.Background()); err != nil {
		t.Fatal(err)
	}
}
