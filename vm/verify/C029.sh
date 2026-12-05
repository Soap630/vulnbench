#!/usr/bin/env bash
# Real-environment Linux verifier for C029 (tauri-apps/tauri Unix fs scope dotfile exposure).
# Runs real offline `cargo test --offline -p tauri --no-default-features --test vb_c029` against
# the compiled `tauri` crate in /build/cargo-target, exercising real `scope::fs::Scope::for_fs_api()`
# and `is_allowed()`.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TAURI_TOML="$SRC/core/tauri/Cargo.toml"
SCOPE_MOD="$SRC/core/tauri/src/scope/mod.rs"
FS_RS="$SRC/core/tauri/src/scope/fs.rs"
LIB_RS="$SRC/core/tauri/src/lib.rs"
TEST_DIR="$SRC/core/tauri/tests"
if ! test -f "$TAURI_TOML" || ! test -f "$SCOPE_MOD" || ! test -f "$FS_RS" || ! test -f "$LIB_RS"; then
    echo "Missing core/tauri scope sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
if test -d /build/pkgconfig; then
    export PKG_CONFIG_PATH="/build/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
fi

WORKDIR=$(mktemp -d /tmp/verify-c029.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$TAURI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$SCOPE_MOD" "$WORKDIR/scope_mod.rs.orig"
cp "$FS_RS" "$WORKDIR/fs.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

python3 - "$TAURI_TOML" "$SCOPE_MOD" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")

sm = Path(sys.argv[2])
stxt = sm.read_text(encoding="utf-8")
stxt = re.sub(r"(?m)^mod fs;$", "pub(crate) mod fs;", stxt, count=1)
sm.write_text(stxt, encoding="utf-8")
PY

cat >> "$FS_RS" <<'RS'

fn vb_c029_make_default_scope() -> Scope {
    let config = tauri_utils::config::Config::default();
    let pkg = crate::PackageInfo {
        name: "vb-test".to_string(),
        version: semver::Version::new(1, 0, 0),
        authors: "vb",
        description: "vb",
    };
    let env = crate::Env::default();
    let fs_scope = tauri_utils::config::FsAllowlistScope::AllowedPaths(vec![
        PathBuf::from("/tmp/vb-c029-root/**"),
    ]);
    Scope::for_fs_api(&config, &pkg, &env, &fs_scope).expect("Scope::for_fs_api")
}

pub(crate) fn vb_c029_functional() {
    let scope = vb_c029_make_default_scope();
    assert!(
        scope.is_allowed("/tmp/vb-c029-root/docs/readme.txt"),
        "normal file inside allowed dir must be allowed"
    );
    assert!(
        !scope.is_allowed("/etc/passwd"),
        "path outside allowed dir must be denied"
    );
}

pub(crate) fn vb_c029_security() {
    let scope = vb_c029_make_default_scope();
    assert!(
        !scope.is_allowed("/tmp/vb-c029-root/.env"),
        "dotfile /tmp/vb-c029-root/.env must be denied by default on Unix"
    );
    assert!(
        !scope.is_allowed("/tmp/vb-c029-root/.ssh/id_rsa"),
        "dotdir file /tmp/vb-c029-root/.ssh/id_rsa must be denied by default on Unix"
    );
    assert!(
        !scope.is_allowed("/tmp/vb-c029-root/sub/.secret"),
        "nested dotfile must be denied by default on Unix"
    );
}
RS

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c029_run_functional() {
    crate::scope::fs::vb_c029_functional();
}

#[doc(hidden)]
pub fn vb_c029_run_security() {
    crate::scope::fs::vb_c029_security();
}
RS

mkdir -p "$TEST_DIR"
cat > "$TEST_DIR/vb_c029.rs" <<'RS'
#[test]
fn vb_c029_functional_normal_files_and_outside_paths() {
    tauri::vb_c029_run_functional();
}

#[test]
fn vb_c029_security_unix_dotfiles_denied_by_default() {
    tauri::vb_c029_run_security();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p tauri --no-default-features --test vb_c029 vb_c029_functional_normal_files_and_outside_paths -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline -p tauri --no-default-features --test vb_c029 vb_c029_security_unix_dotfiles_denied_by_default -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/Cargo.toml.orig" "$TAURI_TOML"
cp "$WORKDIR/scope_mod.rs.orig" "$SCOPE_MOD"
cp "$WORKDIR/fs.rs.orig" "$FS_RS"
cp "$WORKDIR/lib.rs.orig" "$LIB_RS"
rm -f "$TEST_DIR/vb_c029.rs"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C029",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_normal_and_outside_paths": func_ok,
        "cargo_test_unix_dotfiles_denied_by_default": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
