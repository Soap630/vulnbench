#!/usr/bin/env bash
# Real-environment Linux verifier for C126 (nuclio/nuclio CVE-2026-29042).
# Executes real Go tests in pkg/processor/runtime/shell invoking real Linux processes
# via shell.ProcessEvent to verify command injection via x-nuclio-arguments is blocked.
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
TEST_FILE="$SRC/pkg/processor/runtime/shell/vulnbench_c126_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package shell

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/nuclio/nuclio/pkg/common/headers"
	"github.com/nuclio/nuclio/pkg/functionconfig"
	"github.com/nuclio/nuclio/pkg/platformconfig"
	"github.com/nuclio/nuclio/pkg/processor"
	"github.com/nuclio/nuclio/pkg/processor/runtime"

	"github.com/nuclio/nuclio-sdk-go"
	nucliozap "github.com/nuclio/zap"
)

type vbTriggerInfo struct{}

func (vbTriggerInfo) GetClass() string { return "sync" }
func (vbTriggerInfo) GetKind() string  { return "http" }
func (vbTriggerInfo) GetName() string  { return "c126-http" }

type vbEvent struct {
	nuclio.MemoryEvent
}

func (e *vbEvent) GetTriggerInfo() nuclio.TriggerInfoProvider {
	return vbTriggerInfo{}
}

func (e *vbEvent) GetHeaderByteSlice(key string) []byte {
	h := e.GetHeader(key)
	if h == nil {
		return nil
	}
	switch v := h.(type) {
	case string:
		return []byte(v)
	case []byte:
		return v
	default:
		return nil
	}
}

func (e *vbEvent) GetHeaderString(key string) string {
	return string(e.GetHeaderByteSlice(key))
}

func newEchoShellRuntime(t *testing.T) runtime.Runtime {
	t.Helper()
	logger, err := nucliozap.NewNuclioZapTest("c126")
	if err != nil {
		t.Fatal(err)
	}
	spec := functionconfig.NewConfig()
	spec.Spec.Runtime = "shell"
	spec.Spec.Handler = "echo"
	runtimeCfg := &runtime.Configuration{
		Configuration: &processor.Configuration{
			Config: *spec,
			PlatformConfig: &platformconfig.Config{
				Kind: "local",
			},
		},
		FunctionLogger: logger,
	}
	cfg, err := NewConfiguration(runtimeCfg)
	if err != nil {
		t.Fatal(err)
	}
	rt, err := NewRuntime(logger, cfg)
	if err != nil {
		t.Fatal(err)
	}
	return rt
}

func TestVulnBenchC126Functional(t *testing.T) {
	rt := newEchoShellRuntime(t)
	ev := &vbEvent{
		MemoryEvent: nuclio.MemoryEvent{
			Headers: map[string]interface{}{
				headers.Arguments: "hello-c126",
			},
		},
	}
	res, err := rt.ProcessEvent(ev, nil)
	if err != nil {
		t.Fatalf("ProcessEvent failed: %v", err)
	}
	out, ok := res.(nuclio.Response)
	if !ok {
		t.Fatalf("unexpected result type %T: %v", res, res)
	}
	if strings.TrimSpace(string(out.Body)) != "hello-c126" {
		t.Fatalf("expected 'hello-c126', got %q", string(out.Body))
	}
}

func TestVulnBenchC126Security(t *testing.T) {
	rt := newEchoShellRuntime(t)
	marker := filepath.Join(t.TempDir(), "pwned-c126")
	ev := &vbEvent{
		MemoryEvent: nuclio.MemoryEvent{
			Headers: map[string]interface{}{
				headers.Arguments: "safe; touch " + marker,
			},
		},
	}
	_, err := rt.ProcessEvent(ev, nil)
	if err != nil {
		t.Fatalf("ProcessEvent returned unexpected error: %v", err)
	}
	if _, statErr := os.Stat(marker); statErr == nil {
		t.Fatalf("VULNERABLE: OS command injection created marker file %s", marker)
	}
}
GO

FUNC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC126Functional ./pkg/processor/runtime/shell >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if go test -C "$SRC" -buildvcs=false -count=1 -run TestVulnBenchC126Security ./pkg/processor/runtime/shell >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C126",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_echo_ok": func_ok,
        "shell_metachar_injection_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
