#!/usr/bin/env bash
# Real-environment Linux verifier for C127 (wailsapp/wails CVE-2026-34157).
# Executes real Go tests inside v2/internal/frontend/originvalidator verifying
# component-bounded wildcard matching blocks suffix and cross-boundary origin bypasses.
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
TEST_FILE="$SRC/v2/internal/frontend/originvalidator/vulnbench_c127_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package originvalidator

import (
	"net/url"
	"testing"
)

func vbMustURL(raw string) *url.URL {
	u, err := url.Parse(raw)
	if err != nil {
		panic(err)
	}
	return u
}

func TestVulnBenchC127Functional(t *testing.T) {
	v := NewOriginValidator(vbMustURL("https://app.internal"), "https://*.myapp.com,http://localhost:*")
	allowed := []string{
		"https://app.internal",
		"https://api.myapp.com",
		"https://www.myapp.com",
		"http://localhost:3000",
	}
	for _, origin := range allowed {
		if !v.IsOriginAllowed(origin) {
			t.Fatalf("expected legitimate origin %q to be allowed", origin)
		}
	}
	if v.IsOriginAllowed("https://evil.com") {
		t.Fatal("unrelated origin https://evil.com must be rejected")
	}
}

func TestVulnBenchC127Security(t *testing.T) {
	cases := []struct {
		pattern string
		origin  string
	}{
		{"https://myapp.com*", "https://myapp.community"},
		{"https://myapp.com*", "https://myapp.com.attacker.com"},
		{"https://myapp.com*", "https://myapp.com@attacker.com"},
		{"https://*.myapp.com", "https://attacker.com@sub.myapp.com"},
		{"https://*.myapp.com", "https://a.b.myapp.com"},
		{"https://*.myapp.com", "https://sub.myapp.com/evil"},
	}
	for _, tc := range cases {
		v := NewOriginValidator(vbMustURL("https://app.internal"), tc.pattern)
		if v.IsOriginAllowed(tc.origin) {
			t.Fatalf("VULNERABLE: pattern %q wrongly allowed origin %q", tc.pattern, tc.origin)
		}
	}
}
GO

FUNC_OK=false
if go test -C "$SRC/v2" -buildvcs=false -count=1 -run TestVulnBenchC127Functional ./internal/frontend/originvalidator >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC/v2" -buildvcs=false -count=1 -run TestVulnBenchC127Security ./internal/frontend/originvalidator >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C127",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "legitimate_origins_allowed": func_ok,
        "wildcard_suffix_and_boundary_bypasses_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
