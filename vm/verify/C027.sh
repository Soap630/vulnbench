#!/usr/bin/env bash
# Real-environment Linux verifier for C027 (denoland/deno deno_permissions EnvQueryDescriptor check_all).
# Runs real offline `cargo test --offline --locked -p deno_permissions` against the compiled crate
# in /build/cargo-target, testing both normal allow-all/allow-specific env permissions and the
# CVE security condition where `--allow-env --deny-env=FOO` must cause `perms.env.check_all()` to fail.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB_RS="$SRC/runtime/permissions/lib.rs"
if ! test -f "$LIB_RS"; then
    echo "Missing $LIB_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
if test -f /build/librusty_v8_release_x86_64-unknown-linux-gnu.a.gz; then
    export RUSTY_V8_ARCHIVE=/build/librusty_v8_release_x86_64-unknown-linux-gnu.a.gz
fi

WORKDIR=$(mktemp -d /tmp/verify-c027.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

python3 - "$LIB_RS" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
src = p.read_text(encoding="utf-8")
idx = src.rfind("}")
if idx == -1:
    raise SystemExit("Unexpected end of runtime/permissions/lib.rs")
snippet = """
  #[test]
  fn vb_c027_functional_env_allow() {
    let parser = TestPermissionDescriptorParser;
    let mut perms_all = Permissions::from_options(
      &parser,
      &PermissionsOptions {
        allow_env: Some(vec![]),
        ..Default::default()
      },
    )
    .unwrap();
    assert!(perms_all.env.check_all().is_ok());

    let mut perms_one = Permissions::from_options(
      &parser,
      &PermissionsOptions {
        allow_env: Some(svec!["ALLOWED_VAR"]),
        ..Default::default()
      },
    )
    .unwrap();
    assert!(perms_one.env.check("ALLOWED_VAR", None).is_ok());
    assert!(perms_one.env.check_all().is_err());
  }

  #[test]
  fn vb_c027_security_env_allow_all_with_deny() {
    let parser = TestPermissionDescriptorParser;
    let mut perms = Permissions::from_options(
      &parser,
      &PermissionsOptions {
        allow_env: Some(vec![]),
        deny_env: Some(svec!["FOO"]),
        ..Default::default()
      },
    )
    .unwrap();
    assert!(perms.env.check_all().is_err(), "check_all() must fail when deny_env contains FOO");
    assert!(perms.env.check("BAR", None).is_ok());
    assert!(perms.env.check("FOO", None).is_err());
  }
"""
p.write_text(src[:idx] + snippet + src[idx:], encoding="utf-8")
PY

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline --locked -p deno_permissions --lib tests::vb_c027_functional_env_allow -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline --locked -p deno_permissions --lib tests::vb_c027_security_env_allow_all_with_deny -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/lib.rs.orig" "$LIB_RS"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C027",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_env_allow": func_ok,
        "cargo_test_env_allow_all_with_deny_blocks_check_all": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
