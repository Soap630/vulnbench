#!/usr/bin/env bash
# Real-environment Linux verifier for C093 (xyproto/algernon FilePage Windows filename alias bypass).
# Zero mocks: runs real Go 1.26 `go test` inside /build/src/engine invoking real (*Config).FilePage()
# against real files on disk (hello.txt vs secret.lua::$DATA, secret.lua., secret.lua ).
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
TEST_FILE="$SRC/engine/vulnbench_c093_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package engine

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func setupAlgernonConfig(t *testing.T) *Config {
	t.Helper()
	ac, err := New("algernon-vulnbench", "vulnbench-test")
	if err != nil {
		t.Fatalf("engine.New: %v", err)
	}
	return ac
}

func TestVulnBenchC093Functional(t *testing.T) {
	ac := setupAlgernonConfig(t)
	dir := t.TempDir()
	okFile := filepath.Join(dir, "hello.txt")
	if err := os.WriteFile(okFile, []byte("hello-algernon"), 0o644); err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodGet, "/hello.txt", nil)
	rec := httptest.NewRecorder()
	ac.FilePage(rec, req, okFile, "")
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "hello-algernon") {
		t.Fatalf("expected 200 with body for hello.txt, got code=%d body=%q", rec.Code, rec.Body.String())
	}
}

func TestVulnBenchC093Security(t *testing.T) {
	ac := setupAlgernonConfig(t)
	dir := t.TempDir()
	aliases := []string{"secret.lua::$DATA", "secret.lua.", "secret.lua "}
	for _, name := range aliases {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte("SECRET_LUA_SOURCE"), 0o644); err != nil {
			t.Fatalf("WriteFile(%q): %v", name, err)
		}
		req := httptest.NewRequest(http.MethodGet, "/probe", nil)
		rec := httptest.NewRecorder()
		ac.FilePage(rec, req, p, "")
		if rec.Code != http.StatusNotFound {
			t.Fatalf("VULNERABLE: FilePage served %q with status %d (body=%q), expected 404", name, rec.Code, rec.Body.String())
		}
		if strings.Contains(rec.Body.String(), "SECRET_LUA_SOURCE") {
			t.Fatalf("VULNERABLE: FilePage leaked source for %q", name)
		}
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC093Functional ./engine >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC093Security ./engine >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
out_json = Path(sys.argv[3])
report = {
    "case_id": "C093",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_txt_served_200": func_ok,
        "windows_alias_filenames_404": sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
