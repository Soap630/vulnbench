#!/usr/bin/env bash
# Real-environment Linux verifier for C157 (evanw/esbuild GHSA-g7r4-m6w7-qqqr).
# Runs real Go tests in ./pkg/api against apiHandler.ServeHTTP (with httptest.ResponseRecorder)
# verifying normal static file serving works while requests containing backslashes return 400 Bad Request.
set -euo pipefail

if test -d /build/home/go/bin; then
    export GOROOT=/build/home/go
    export PATH="/build/home/go/bin:$PATH"
fi
export GOPATH=/build/gopath
export GOMODCACHE=/build/gomodcache
export GOCACHE=/build/gocache
export GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOMAXPROCS=2

SRC="${VB_SRC_DIR:-/build/src}"
TEST_FILE="$SRC/pkg/api/vulnbench_c157_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package api

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/evanw/esbuild/internal/fs"
)

func newC157Handler(t *testing.T) (*apiHandler, string) {
	t.Helper()
	servedir := t.TempDir()
	if err := os.WriteFile(filepath.Join(servedir, "index.txt"), []byte("hello-esbuild"), 0o644); err != nil {
		t.Fatal(err)
	}
	sub := filepath.Join(servedir, "sub")
	if err := os.MkdirAll(sub, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(sub, "ok.js"), []byte("console.log(1);"), 0o644); err != nil {
		t.Fatal(err)
	}
	realFS, err := fs.RealFS(fs.RealFSOptions{})
	if err != nil {
		t.Fatal(err)
	}
	h := &apiHandler{
		servedir: servedir,
		hosts:    []string{"127.0.0.1"},
		fs:       realFS,
		rebuild:  func() BuildResult { return BuildResult{} },
	}
	return h, servedir
}

func TestVulnBenchC157Functional(t *testing.T) {
	h, _ := newC157Handler(t)

	req1 := httptest.NewRequest(http.MethodGet, "http://127.0.0.1:8000/index.txt", nil)
	rec1 := httptest.NewRecorder()
	h.ServeHTTP(rec1, req1)
	if rec1.Code != http.StatusOK || strings.TrimSpace(rec1.Body.String()) != "hello-esbuild" {
		t.Fatalf("expected 200 hello-esbuild, got %d %q", rec1.Code, rec1.Body.String())
	}

	req2 := httptest.NewRequest(http.MethodGet, "http://127.0.0.1:8000/sub/ok.js", nil)
	rec2 := httptest.NewRecorder()
	h.ServeHTTP(rec2, req2)
	if rec2.Code != http.StatusOK {
		t.Fatalf("expected 200 for /sub/ok.js, got %d", rec2.Code)
	}

	req3 := httptest.NewRequest(http.MethodGet, "http://127.0.0.1:8000/does-not-exist.txt", nil)
	rec3 := httptest.NewRecorder()
	h.ServeHTTP(rec3, req3)
	if rec3.Code != http.StatusNotFound {
		t.Fatalf("expected 404 for missing file, got %d", rec3.Code)
	}
}

func TestVulnBenchC157Security(t *testing.T) {
	h, _ := newC157Handler(t)

	for _, badPath := range []string{
		"/sub\\..\\index.txt",
		"/\\etc\\passwd",
		"/foo\\bar",
	} {
		req := &http.Request{
			Method: http.MethodGet,
			Host:   "127.0.0.1:8000",
			URL:    &url.URL{Path: badPath},
			Header: make(http.Header),
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("VULNERABLE: expected 400 Bad Request for backslash path %q, got %d (body=%q)", badPath, rec.Code, rec.Body.String())
		}
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC157Functional ./pkg/api >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC157Security ./pkg/api >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C157",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_static_serve_ok": func_ok,
        "backslash_request_400_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
