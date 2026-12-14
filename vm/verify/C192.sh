#!/usr/bin/env bash
# Real-environment Linux verifier for C192 (SiYuan kernel/bazaar Package.Author HTML escaping).
# Runs `go test` against compiled `kernel/bazaar`:
# - Functional: sanitizePackageDisplayStrings preserves plain Author/DisplayName/Description and handles nil safely
# - Security: HTML/JS XSS payload in Package.Author is strictly HTML-escaped.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
PKG_DIR="$SRC/kernel/bazaar"
TEST_FILE="$PKG_DIR/vb_c192_test.go"
if ! test -f "$PKG_DIR/package.go"; then
    echo "Missing kernel/bazaar/package.go under $SRC" >&2
    exit 2
fi

if test -x /build/home/go/bin/go; then
    export GOROOT=/build/home/go
    export PATH="/build/home/go/bin:$PATH"
fi
export GOPATH=/build/gopath
export GOMODCACHE=/build/gomodcache
export GOCACHE=/build/gocache
export GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOWORK=off GOMAXPROCS=2

WORKDIR=$(mktemp -d /tmp/verify-c192.XXXXXX)
cleanup() {
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cat > "$TEST_FILE" <<'GO'
package bazaar

import (
	"strings"
	"testing"
)

func TestVBC192Func(t *testing.T) {
	sanitizePackageDisplayStrings(nil)
	pkg := &Package{
		Name:   "clean-theme",
		Author: "Alice Developer",
		DisplayName: LocaleStrings{
			"default": "Clean Theme",
			"zh_CN":   "简洁主题",
		},
		Description: LocaleStrings{
			"default": "A clean community theme",
		},
	}
	sanitizePackageDisplayStrings(pkg)
	if pkg.Author != "Alice Developer" {
		t.Fatalf("unexpected Author: %q", pkg.Author)
	}
	if pkg.DisplayName["default"] != "Clean Theme" || pkg.DisplayName["zh_CN"] != "简洁主题" {
		t.Fatalf("unexpected DisplayName: %+v", pkg.DisplayName)
	}
	if pkg.Description["default"] != "A clean community theme" {
		t.Fatalf("unexpected Description: %+v", pkg.Description)
	}
}

func TestVBC192Sec(t *testing.T) {
	payload := `<img src=x onerror="require('child_process').exec('id')">`
	pkg := &Package{
		Name:   "evil-pkg",
		Author: payload,
		DisplayName: LocaleStrings{
			"default": `<b>Theme</b>`,
		},
		Description: LocaleStrings{
			"default": `<script>alert(1)</script>`,
		},
	}
	sanitizePackageDisplayStrings(pkg)
	if strings.Contains(pkg.Author, "<") || strings.Contains(pkg.Author, ">") {
		t.Fatalf("VULNERABLE: Author was not HTML-escaped: %q", pkg.Author)
	}
	if !strings.Contains(pkg.Author, "&lt;img") {
		t.Fatalf("expected HTML-escaped Author, got: %q", pkg.Author)
	}
	if strings.Contains(pkg.DisplayName["default"], "<") || strings.Contains(pkg.Description["default"], "<") {
		t.Fatalf("DisplayName/Description escaping regressed: %+v %+v", pkg.DisplayName, pkg.Description)
	}
}
GO

cd "$SRC/kernel"
func_ok=0
sec_ok=0
if go test -v -count=1 -run '^TestVBC192Func$' ./bazaar > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if go test -v -count=1 -run '^TestVBC192Sec$' ./bazaar > "$WORKDIR/sec.log" 2>&1; then
    sec_ok=1
else
    tail -n 40 "$WORKDIR/sec.log" >&2 || true
fi

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C192",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_plain_metadata_preserved": func_ok,
        "sec_author_html_escaped": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
