#!/usr/bin/env bash
# Real-environment Linux verifier for C130 (xyproto/algernon CVE-2026-68548).
# Runs real Go tests with embedded BoltDB (permissionbolt) via Algernon's vendored
# permission middleware, verifying case-variant /Admin/panel requests are rejected.
set -euo pipefail

if test -d /build/home/go/bin; then
    export GOROOT=/build/home/go
    export PATH="/build/home/go/bin:$PATH"
fi
export GOPATH=/build/gopath
export GOMODCACHE=/build/gomodcache
export GOCACHE=/build/gocache
export GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOWORK=off GOMAXPROCS=2

SRC="${VB_SRC_DIR:-/build/src}"
TEST_FILE="$SRC/engine/vulnbench_c130_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package engine

import (
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"

	"github.com/xyproto/permissionbolt/v2"
)

func newBoltPerms(t *testing.T) *permissionbolt.Permissions {
	t.Helper()
	dbPath := filepath.Join(t.TempDir(), "algernon_perm.db")
	perm, err := permissionbolt.NewWithConf(dbPath)
	if err != nil {
		t.Fatalf("permissionbolt.NewWithConf: %v", err)
	}
	perm.Clear()
	perm.SetAdminPath([]string{"/admin"})
	perm.SetUserPath([]string{"/user"})
	perm.SetPublicPath([]string{"/"})
	return perm
}

func TestVulnBenchC130Functional(t *testing.T) {
	perm := newBoltPerms(t)
	pubReq := httptest.NewRequest(http.MethodGet, "/public/index.html", nil)
	if perm.Rejected(httptest.NewRecorder(), pubReq) {
		t.Fatal("expected /public/index.html to be allowed")
	}
	adminReq := httptest.NewRequest(http.MethodGet, "/admin/panel", nil)
	if !perm.Rejected(httptest.NewRecorder(), adminReq) {
		t.Fatal("expected unauthenticated /admin/panel to be rejected")
	}
}

func TestVulnBenchC130Security(t *testing.T) {
	perm := newBoltPerms(t)
	for _, p := range []string{"/Admin/panel", "/ADMIN/secret", "/User/profile", "/USER/data"} {
		req := httptest.NewRequest(http.MethodGet, p, nil)
		if !perm.Rejected(httptest.NewRecorder(), req) {
			t.Fatalf("VULNERABLE: case-variant protected path %q bypassed authorization check", p)
		}
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -mod=vendor -buildvcs=false -count=1 -run TestVulnBenchC130Functional ./engine >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -mod=vendor -buildvcs=false -count=1 -run TestVulnBenchC130Security ./engine >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C130",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_public_and_lowercase_admin_ok": func_ok,
        "case_variant_paths_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
