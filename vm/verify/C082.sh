#!/usr/bin/env bash
# Real-environment Linux verifier for C082 (filebrowser/filebrowser archive Zip Slip via backslash).
# Zero mocks: runs real Go 1.26 `go test` inside /build/src/http invoking rawHandler over HTTP
# on a real Linux directory containing both a normal file and a legal POSIX backslash filename.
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
TEST_FILE="$SRC/http/vulnbench_c082_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package fbhttp

import (
	"archive/zip"
	"bytes"
	"net/http"
	"net/http/httptest"
	"os"
	"path"
	"path/filepath"
	"strings"
	"testing"

	"github.com/filebrowser/filebrowser/v2/settings"
	"github.com/filebrowser/filebrowser/v2/users"
)

func downloadZipEntries(t *testing.T, filesToCreate map[string]string) []string {
	t.Helper()
	root := t.TempDir()
	userScope := filepath.Join(root, "user")
	dir := filepath.Join(userScope, "ziptest")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	for name, content := range filesToCreate {
		full := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte(content), 0o644); err != nil {
			t.Fatalf("WriteFile(%q): %v", name, err)
		}
	}
	key := []byte("vulnbench-c082-key")
	perm := users.Permissions{Download: true}
	st := scopedUserStorage(t, userScope, perm, key)
	signed := signToken(t, perm, key)

	req, _ := http.NewRequest(http.MethodGet, "/ziptest?algo=zip", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(rawHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}
	zr, err := zip.NewReader(bytes.NewReader(rec.Body.Bytes()), int64(rec.Body.Len()))
	if err != nil {
		t.Fatalf("zip.NewReader: %v", err)
	}
	var names []string
	for _, f := range zr.File {
		names = append(names, f.Name)
	}
	return names
}

func TestVulnBenchC082Functional(t *testing.T) {
	entries := downloadZipEntries(t, map[string]string{
		"sub/hello.txt": "hello world",
	})
	found := false
	for _, e := range entries {
		if e == "sub/hello.txt" {
			found = true
		}
	}
	if !found {
		t.Fatalf("expected normal entry sub/hello.txt in archive, got %v", entries)
	}
}

func TestVulnBenchC082Security(t *testing.T) {
	entries := downloadZipEntries(t, map[string]string{
		`..\..\evil.sh`: "#!/bin/sh\necho PWNED\n",
	})
	if len(entries) == 0 {
		t.Fatal("archive had no entries")
	}
	for _, name := range entries {
		if strings.HasPrefix(name, "/") || strings.Contains(name, `\`) || path.Clean("/"+name) != "/"+name {
			t.Fatalf("VULNERABLE: unsafe archive entry escapes root: %q", name)
		}
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC082Functional ./http >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC082Security ./http >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
out_json = Path(sys.argv[3])
report = {
    "case_id": "C082",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_zip_download_ok": func_ok,
        "backslash_zip_slip_blocked": sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
