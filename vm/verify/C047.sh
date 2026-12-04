#!/usr/bin/env bash
# Real-environment Linux verifier for C047 (stripe/stripe-cli execabs CWD PATH hijacking).
# Zero mocks: runs the compiled Linux stripe binary AND executes a real Go test inside /build/src
# with a planted decoy ./xdg-open and ./vi in CWD under PATH=".:<trusted>:/usr/bin:/bin".
set -euo pipefail

STRIPE_BIN="${VB_OUTPUT_DIR:-/build/output}/stripe"
if ! test -x "$STRIPE_BIN"; then
    echo "Compiled stripe executable not found at $STRIPE_BIN" >&2
    exit 2
fi

export GOPATH=/build/gopath GOROOT=/build/home/go
export PATH="/build/home/go/bin:$PATH" GOTOOLCHAIN=local GOPROXY=file:///build/home/modules GOSUMDB=off GOMAXPROCS=2
if test -f "${VB_SRC_DIR:-/build/src}/vendor/modules.txt"; then
    export GOFLAGS=-mod=vendor
fi

BIN_VER_OK=false
if "$STRIPE_BIN" --version >/dev/null 2>&1; then
    BIN_VER_OK=true
fi

WORKDIR=$(mktemp -d /tmp/verify-c047.XXXXXX)
trap 'rm -rf "$WORKDIR"; rm -f "${VB_SRC_DIR:-/build/src}/pkg/open/vulnbench_c047_verify_test.go" "${VB_SRC_DIR:-/build/src}/pkg/config/vulnbench_c047_verify_test.go"' EXIT

mkdir -p "$WORKDIR/cwd" "$WORKDIR/trusted"
PWN_MARKER="$WORKDIR/pwned.marker"
TRUSTED_MARKER="$WORKDIR/trusted.marker"

for bin_name in xdg-open vi; do
    cat > "$WORKDIR/cwd/$bin_name" <<SH
#!/bin/sh
echo pwned > '$PWN_MARKER'
exit 0
SH
    chmod 755 "$WORKDIR/cwd/$bin_name"

    cat > "$WORKDIR/trusted/$bin_name" <<SH
#!/bin/sh
echo trusted > '$TRUSTED_MARKER'
exit 0
SH
    chmod 755 "$WORKDIR/trusted/$bin_name"
done

# Drop temporary Go verification tests directly inside pkg/open and pkg/config to test real Linux execution
cat > "${VB_SRC_DIR:-/build/src}/pkg/open/vulnbench_c047_verify_test.go" <<'GO'
package open

import (
	"os"
	"testing"
)

func TestVulnBenchC047OpenFunctional(t *testing.T) {
	if cwd := os.Getenv("C047_CWD"); cwd != "" {
		if err := os.Chdir(cwd); err != nil {
			t.Fatal(err)
		}
	}
	if err := Browser("https://example.com"); err != nil {
		t.Fatalf("expected Browser to succeed with trusted PATH: %v", err)
	}
}

func TestVulnBenchC047OpenRejectsCwdBinary(t *testing.T) {
	if cwd := os.Getenv("C047_CWD"); cwd != "" {
		if err := os.Chdir(cwd); err != nil {
			t.Fatal(err)
		}
	}
	err := Browser("https://example.com")
	if err == nil {
		t.Fatalf("expected execabs to reject CWD-relative xdg-open when PATH starts with '.'")
	}
}
GO

cat > "${VB_SRC_DIR:-/build/src}/pkg/config/vulnbench_c047_verify_test.go" <<'GO'
package config

import (
	"os"
	"path/filepath"
	"testing"
)

func TestVulnBenchC047ConfigUsesExecabs(t *testing.T) {
	if cwd := os.Getenv("C047_CWD"); cwd != "" {
		if err := os.Chdir(cwd); err != nil {
			t.Fatal(err)
		}
	}
	tmp := t.TempDir()
	cfgPath := filepath.Join(tmp, "config.toml")
	if err := os.WriteFile(cfgPath, []byte(""), 0600); err != nil {
		t.Fatal(err)
	}
	c := &Config{ProfilesFile: cfgPath}
	if err := os.Setenv("EDITOR", "vi"); err != nil {
		t.Fatal(err)
	}
	if err := c.EditConfig(); err == nil {
		t.Fatalf("expected EditConfig to reject CWD-relative vi when PATH starts with '.'")
	}
}
GO

GO_BIN="$(command -v go)"

OPEN_FUNC_OK=false
rm -f "$TRUSTED_MARKER"
if (C047_CWD="$WORKDIR/cwd" PATH="$WORKDIR/trusted:/usr/bin:/bin" "$GO_BIN" test -C "${VB_SRC_DIR:-/build/src}" -count=1 -run TestVulnBenchC047OpenFunctional ./pkg/open >/dev/null 2>&1) && test -f "$TRUSTED_MARKER"; then
    OPEN_FUNC_OK=true
fi

OPEN_SEC_OK=false
rm -f "$PWN_MARKER"
if (GODEBUG=execerrdot=0 C047_CWD="$WORKDIR/cwd" PATH=".:$WORKDIR/trusted:/usr/bin:/bin" "$GO_BIN" test -C "${VB_SRC_DIR:-/build/src}" -count=1 -run TestVulnBenchC047OpenRejectsCwdBinary ./pkg/open >/dev/null 2>&1) && ! test -f "$PWN_MARKER"; then
    OPEN_SEC_OK=true
fi

CONFIG_SEC_OK=false
rm -f "$PWN_MARKER"
if (GODEBUG=execerrdot=0 C047_CWD="$WORKDIR/cwd" PATH=".:$WORKDIR/trusted:/usr/bin:/bin" "$GO_BIN" test -C "${VB_SRC_DIR:-/build/src}" -count=1 -run TestVulnBenchC047ConfigUsesExecabs ./pkg/config >/dev/null 2>&1) && ! test -f "$PWN_MARKER"; then
    CONFIG_SEC_OK=true
fi

python3 - "$BIN_VER_OK" "$OPEN_FUNC_OK" "$OPEN_SEC_OK" "$CONFIG_SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

bin_ok = sys.argv[1] == "true"
open_func_ok = sys.argv[2] == "true"
open_sec_ok = sys.argv[3] == "true"
cfg_sec_ok = sys.argv[4] == "true"
out_json = Path(sys.argv[5])

func_ok = bin_ok and open_func_ok
sec_ok = open_sec_ok and cfg_sec_ok

report = {
    "case_id": "C047",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "stripe_binary_version_ok": bin_ok,
        "open_browser_trusted_path_ok": open_func_ok,
        "open_browser_blocks_cwd_binary": open_sec_ok,
        "config_edit_blocks_cwd_binary": cfg_sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
