#!/usr/bin/env bash
# Real-environment Linux verifier for C128 (filebrowser/filebrowser CVE-2026-54093).
# Executes real Go tests in ./files against real Linux BasePathFs and OS symlinks,
# verifying in-scope files/symlinks work while out-of-scope symlinks are rejected.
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
TEST_FILE="$SRC/files/vulnbench_c128_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package files

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/spf13/afero"
)

func setupScopedTree(t *testing.T) (afero.Fs, string) {
	t.Helper()
	root := t.TempDir()
	scopeDir := filepath.Join(root, "user")
	outsideDir := filepath.Join(root, "outside")
	if err := os.MkdirAll(scopeDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(outsideDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(scopeDir, "hello.txt"), []byte("hello"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(outsideDir, "secret.txt"), []byte("top-secret"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink("hello.txt", filepath.Join(scopeDir, "in_link.txt")); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(filepath.Join(outsideDir, "secret.txt"), filepath.Join(scopeDir, "escape_link.txt")); err != nil {
		t.Fatal(err)
	}
	fsys := afero.NewBasePathFs(afero.NewOsFs(), scopeDir)
	return fsys, scopeDir
}

type allowAllChecker struct{}

func (allowAllChecker) Check(string) bool { return true }

func TestVulnBenchC128Functional(t *testing.T) {
	fsys, _ := setupScopedTree(t)
	fi, err := NewFileInfo(&FileOptions{Fs: fsys, Path: "/hello.txt", Checker: allowAllChecker{}})
	if err != nil || fi == nil || fi.Name != "hello.txt" {
		t.Fatalf("expected normal file stat to succeed, got fi=%v err=%v", fi, err)
	}
	fiLink, err := NewFileInfo(&FileOptions{Fs: fsys, Path: "/in_link.txt", Checker: allowAllChecker{}})
	if err != nil || fiLink == nil {
		t.Fatalf("expected in-scope symlink stat to succeed, got fi=%v err=%v", fiLink, err)
	}
}

func TestVulnBenchC128Security(t *testing.T) {
	fsys, _ := setupScopedTree(t)
	fi, err := NewFileInfo(&FileOptions{Fs: fsys, Path: "/escape_link.txt", Checker: allowAllChecker{}})
	if err == nil && fi != nil {
		t.Fatalf("VULNERABLE: NewFileInfo followed escaping symlink outside scope: %+v", fi)
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC128Functional ./files >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC128Security ./files >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C128",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "in_scope_file_and_symlink_ok": func_ok,
        "escaping_symlink_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
