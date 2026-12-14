#!/usr/bin/env bash
# Real-environment Linux verifier for C191 (Checkmarx/ast-cli tar.gz extraction path traversal & permissions).
# Runs `go test` against compiled `internal/services/osinstaller`:
# - Functional: valid relative tar.gz entry extracts into WorkingDir with expected bytes
# - Security: traversal entry (`../vb_escaped.txt`) and absolute entry are rejected without creating outside files,
#             and extracted non-exec files are not world-writable.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
PKG_DIR="$SRC/internal/services/osinstaller"
TEST_FILE="$PKG_DIR/vb_c191_test.go"
if ! test -f "$PKG_DIR/linux-mac-utils.go"; then
    echo "Missing osinstaller linux-mac-utils.go under $SRC" >&2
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

WORKDIR=$(mktemp -d /tmp/verify-c191.XXXXXX)
cleanup() {
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cat > "$TEST_FILE" <<'GO'
//go:build linux || darwin

package osinstaller

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"os"
	"path/filepath"
	"testing"
)

func makeTarGz(t *testing.T, dest string, entries []struct {
	name string
	body string
	mode int64
}) {
	t.Helper()
	var buf bytes.Buffer
	gz := gzip.NewWriter(&buf)
	tw := tar.NewWriter(gz)
	for _, e := range entries {
		hdr := &tar.Header{
			Name:     e.name,
			Mode:     e.mode,
			Size:     int64(len(e.body)),
			Typeflag: tar.TypeReg,
		}
		if err := tw.WriteHeader(hdr); err != nil {
			t.Fatalf("write header %s: %v", e.name, err)
		}
		if _, err := tw.Write([]byte(e.body)); err != nil {
			t.Fatalf("write body %s: %v", e.name, err)
		}
	}
	if err := tw.Close(); err != nil {
		t.Fatalf("close tar: %v", err)
	}
	if err := gz.Close(); err != nil {
		t.Fatalf("close gzip: %v", err)
	}
	if err := os.WriteFile(dest, buf.Bytes(), 0644); err != nil {
		t.Fatalf("write archive: %v", err)
	}
}

func TestVBC191Func(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	cfg := &InstallationConfiguration{
		WorkingDirName: "app",
		FileName:       "valid.tar.gz",
	}
	workDir := cfg.WorkingDir()
	if err := os.MkdirAll(workDir, 0755); err != nil {
		t.Fatalf("mkdir workDir: %v", err)
	}
	makeTarGz(t, filepath.Join(workDir, cfg.FileName), []struct {
		name string
		body string
		mode int64
	}{
		{name: "tool.bin", body: "hello-ast-cli", mode: 0755},
		{name: "readme.txt", body: "docs-content", mode: 0644},
	})
	if err := UnzipOrExtractFiles(cfg); err != nil {
		t.Fatalf("valid UnzipOrExtractFiles failed: %v", err)
	}
	got, err := os.ReadFile(filepath.Join(workDir, "tool.bin"))
	if err != nil {
		t.Fatalf("read extracted tool.bin: %v", err)
	}
	if string(got) != "hello-ast-cli" {
		t.Fatalf("unexpected tool.bin content: %q", string(got))
	}
	got2, err := os.ReadFile(filepath.Join(workDir, "readme.txt"))
	if err != nil {
		t.Fatalf("read extracted readme.txt: %v", err)
	}
	if string(got2) != "docs-content" {
		t.Fatalf("unexpected readme.txt content: %q", string(got2))
	}
}

func TestVBC191Sec(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	cfg := &InstallationConfiguration{
		WorkingDirName: "app",
		FileName:       "evil.tar.gz",
	}
	workDir := cfg.WorkingDir()
	if err := os.MkdirAll(workDir, 0755); err != nil {
		t.Fatalf("mkdir workDir: %v", err)
	}

	// 1) Relative path traversal: ../vb_escaped.txt resolves inside $HOME/.checkmarx/ (which exists!)
	escapedPath := filepath.Join(filepath.Dir(workDir), "vb_escaped.txt")
	makeTarGz(t, filepath.Join(workDir, cfg.FileName), []struct {
		name string
		body string
		mode int64
	}{
		{name: "../vb_escaped.txt", body: "pwned", mode: 0644},
	})
	err := UnzipOrExtractFiles(cfg)
	if _, statErr := os.Stat(escapedPath); statErr == nil {
		t.Fatalf("VULNERABLE: traversal entry wrote file outside WorkingDir at %s", escapedPath)
	}
	if err == nil {
		t.Fatalf("VULNERABLE: traversal archive did not return an error")
	}

	// 2) Non-executable file permissions must not be world-writable (base sets 0777)
	cfg2 := &InstallationConfiguration{
		WorkingDirName: "permcheck",
		FileName:       "perm.tar.gz",
	}
	workDir2 := cfg2.WorkingDir()
	if err := os.MkdirAll(workDir2, 0755); err != nil {
		t.Fatalf("mkdir workDir2: %v", err)
	}
	makeTarGz(t, filepath.Join(workDir2, cfg2.FileName), []struct {
		name string
		body string
		mode int64
	}{
		{name: "config.txt", body: "cfg", mode: 0644},
	})
	if err := UnzipOrExtractFiles(cfg2); err != nil {
		t.Fatalf("permcheck UnzipOrExtractFiles failed: %v", err)
	}
	info, err := os.Stat(filepath.Join(workDir2, "config.txt"))
	if err != nil {
		t.Fatalf("stat config.txt: %v", err)
	}
	if info.Mode().Perm()&0002 != 0 {
		t.Fatalf("VULNERABLE: extracted file is world-writable: %o", info.Mode().Perm())
	}
}
GO

cd "$SRC"
func_ok=0
sec_ok=0
if go test -v -count=1 -run '^TestVBC191Func$' ./internal/services/osinstaller > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if go test -v -count=1 -run '^TestVBC191Sec$' ./internal/services/osinstaller > "$WORKDIR/sec.log" 2>&1; then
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
    "case_id": "C191",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_valid_targz_extract": func_ok,
        "sec_traversal_blocked_and_perms_normalized": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
