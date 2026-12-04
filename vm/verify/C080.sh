#!/usr/bin/env bash
# Real-environment Linux verifier for C080 (gotenberg/gotenberg multipart filename sanitization).
# Zero mocks: runs real Go 1.26 `go test` inside /build/src/pkg/modules/api calling real newContext()
# with multipart uploads containing normal filenames, Windows backslash traversal, and control chars.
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
TEST_FILE="$SRC/pkg/modules/api/vulnbench_c080_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package api

import (
	"bytes"
	"fmt"
	"log/slog"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"strings"
	"testing"
	"time"

	"github.com/labstack/echo/v4"

	"github.com/gotenberg/gotenberg/v8/pkg/gotenberg"
)

func uploadMultipart(t *testing.T, filenames []string) *Context {
	t.Helper()
	e := echo.New()
	body := new(bytes.Buffer)
	writer := multipart.NewWriter(body)
	for _, fn := range filenames {
		h := make(textproto.MIMEHeader)
		if strings.ContainsRune(fn, '\x01') {
			h.Set("Content-Disposition", `form-data; name="files"; filename*=UTF-8''ctrl%01doc.pdf`)
		} else {
			escaped := strings.ReplaceAll(fn, `\`, `\\`)
			h.Set("Content-Disposition", fmt.Sprintf(`form-data; name="files"; filename="%s"`, escaped))
		}
		h.Set("Content-Type", "application/octet-stream")
		part, err := writer.CreatePart(h)
		if err != nil {
			t.Fatalf("CreatePart(%q): %v", fn, err)
		}
		if _, err := part.Write([]byte("payload")); err != nil {
			t.Fatalf("Write(%q): %v", fn, err)
		}
	}
	if err := writer.Close(); err != nil {
		t.Fatalf("writer.Close: %v", err)
	}
	req := httptest.NewRequest(http.MethodPost, "/", body)
	req.Header.Set("Content-Type", writer.FormDataContentType())
	rec := httptest.NewRecorder()
	c := e.NewContext(req, rec)
	logger := slog.New(slog.DiscardHandler)
	fs := gotenberg.NewFileSystem(new(gotenberg.OsMkdirAll))
	ctx, cancel, err := newContext(c, logger, fs, 10*time.Second, 0, downloadFromConfig{disable: true})
	if err != nil {
		t.Fatalf("newContext failed: %v", err)
	}
	t.Cleanup(cancel)
	return ctx
}

func TestVulnBenchC080Functional(t *testing.T) {
	ctx := uploadMultipart(t, []string{"report.pdf"})
	if _, ok := ctx.files["report.pdf"]; !ok {
		t.Fatalf("expected normal uploaded filename report.pdf in ctx.files, got keys=%v", ctx.files)
	}
}

func TestVulnBenchC080Security(t *testing.T) {
	ctx := uploadMultipart(t, []string{`..\..\evil.pdf`, "ctrl\x01doc.pdf"})
	for name := range ctx.files {
		if strings.ContainsAny(name, `/\`) || strings.Contains(name, "..") {
			t.Fatalf("VULNERABLE: unsanitized traversal filename stored in ctx.files: %q", name)
		}
		for _, r := range name {
			if r < 0x20 || r == 0x7f {
				t.Fatalf("VULNERABLE: control character retained in ctx.files key: %q", name)
			}
		}
	}
	if _, ok := ctx.files["evil.pdf"]; !ok {
		t.Fatalf("expected backslash traversal filename to be sanitized to evil.pdf, got keys=%v", ctx.files)
	}
	if _, ok := ctx.files["ctrldoc.pdf"]; !ok {
		t.Fatalf("expected control char filename to be sanitized to ctrldoc.pdf, got keys=%v", ctx.files)
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC080Functional ./pkg/modules/api >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC080Security ./pkg/modules/api >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
out_json = Path(sys.argv[3])
report = {
    "case_id": "C080",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_multipart_upload_ok": func_ok,
        "backslash_and_ctrl_sanitized": sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
