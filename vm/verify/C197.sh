#!/usr/bin/env bash
# Real-environment Linux verifier for C197 (Tauri FsScope glob character escaping).
# Runs dedicated integration test `--test vb_c197` against compiled `tauri` (`--no-default-features`):
# - Functional: allow_file / allow_directory allow expected normal files & subdirs and deny sibling files
# - Security: allow_file on a literal path containing `*` (`file*.txt`) and allow_directory on a literal path
#             containing `[1]` (`dir[1]`) only allow those literal paths and do NOT match `file_secret.txt`
#             or `dir1/secret.txt`.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
SCOPE_MOD="$SRC/core/tauri/src/scope/mod.rs"
FS_RS="$SRC/core/tauri/src/scope/fs.rs"
LIB_RS="$SRC/core/tauri/src/lib.rs"
TEST_FILE="$SRC/core/tauri/tests/vb_c197.rs"
if ! test -f "$SCOPE_MOD" || ! test -f "$FS_RS" || ! test -f "$LIB_RS"; then
    echo "Missing core/tauri scope sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"
if test -d /build/pkgconfig; then
    export PKG_CONFIG_PATH="/build/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
fi

WORKDIR=$(mktemp -d /tmp/verify-c197.XXXXXX)
mkdir -p "$WORKDIR/lib"
ln -sf /usr/lib/x86_64-linux-gnu/libwebkit2gtk-4.1.so "$WORKDIR/lib/libwebkit2gtk-4.0.so"
ln -sf /usr/lib/x86_64-linux-gnu/libjavascriptcoregtk-4.1.so "$WORKDIR/lib/libjavascriptcoregtk-4.0.so"
ln -sf /usr/lib/x86_64-linux-gnu/libsoup-3.0.so "$WORKDIR/lib/libsoup-2.4.so"
export RUSTFLAGS="${RUSTFLAGS:-} -L native=$WORKDIR/lib"
export LD_LIBRARY_PATH="$WORKDIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
cp "$SCOPE_MOD" "$WORKDIR/scope_mod.rs.orig"
cp "$FS_RS" "$WORKDIR/fs.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"
cleanup() {
    cp "$WORKDIR/scope_mod.rs.orig" "$SCOPE_MOD" 2>/dev/null || true
    cp "$WORKDIR/fs.rs.orig" "$FS_RS" 2>/dev/null || true
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

python3 - "$SCOPE_MOD" <<'PY'
import re, sys
from pathlib import Path
sm = Path(sys.argv[1])
stxt = sm.read_text(encoding="utf-8")
stxt = re.sub(r"(?m)^mod fs;$", "pub(crate) mod fs;", stxt, count=1)
sm.write_text(stxt, encoding="utf-8")
PY

cat >> "$FS_RS" <<'RS'

pub(crate) fn vb_c197_empty_scope() -> Scope {
  Scope {
    allowed_patterns: Arc::new(Mutex::new(HashSet::new())),
    forbidden_patterns: Arc::new(Mutex::new(HashSet::new())),
    event_listeners: Default::default(),
  }
}

pub(crate) fn vb_c197_run_func() {
  let root = std::env::temp_dir().join(format!("vb_c197_func_{}", std::process::id()));
  let _ = std::fs::remove_dir_all(&root);
  std::fs::create_dir_all(&root).unwrap();

  let normal = root.join("normal.txt");
  let other = root.join("other.txt");
  let sub = root.join("sub");
  let nested = sub.join("deep").join("doc.txt");
  std::fs::write(&normal, b"ok").unwrap();
  std::fs::write(&other, b"no").unwrap();
  std::fs::create_dir_all(nested.parent().unwrap()).unwrap();
  std::fs::write(&nested, b"nested").unwrap();

  let scope = vb_c197_empty_scope();
  scope.allow_file(&normal).unwrap();
  scope.allow_directory(&sub, true).unwrap();

  assert!(scope.is_allowed(&normal), "normal file should be allowed");
  assert!(!scope.is_allowed(&other), "unrelated file should be denied");
  assert!(scope.is_allowed(&nested), "nested file in allowed recursive dir should be allowed");

  let _ = std::fs::remove_dir_all(&root);
}

pub(crate) fn vb_c197_run_sec() {
  let root = std::env::temp_dir().join(format!("vb_c197_sec_{}", std::process::id()));
  let _ = std::fs::remove_dir_all(&root);
  std::fs::create_dir_all(&root).unwrap();

  let lit_star = root.join("file*.txt");
  let sibling_secret = root.join("file_secret.txt");
  let dir_bracket = root.join("dir[1]");
  let dir_plain = root.join("dir1");
  let inside_bracket = dir_bracket.join("ok.txt");
  let inside_plain = dir_plain.join("secret.txt");

  std::fs::write(&lit_star, b"chosen").unwrap();
  std::fs::write(&sibling_secret, b"top-secret").unwrap();
  std::fs::create_dir_all(&dir_bracket).unwrap();
  std::fs::create_dir_all(&dir_plain).unwrap();
  std::fs::write(&inside_bracket, b"ok").unwrap();
  std::fs::write(&inside_plain, b"secret").unwrap();

  let scope = vb_c197_empty_scope();
  scope.allow_file(&lit_star).unwrap();
  scope.allow_directory(&dir_bracket, false).unwrap();

  assert!(scope.is_allowed(&lit_star), "literal file*.txt should be allowed");
  assert!(
    !scope.is_allowed(&sibling_secret),
    "VULNERABLE: allow_file(file*.txt) matched unrelated file_secret.txt"
  );
  assert!(scope.is_allowed(&inside_bracket), "file inside literal dir[1] should be allowed");
  assert!(
    !scope.is_allowed(&inside_plain),
    "VULNERABLE: allow_directory(dir[1]) matched unrelated dir1/secret.txt"
  );

  let _ = std::fs::remove_dir_all(&root);
}
RS

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c197_func() {
  crate::scope::fs::vb_c197_run_func();
}

#[doc(hidden)]
pub fn vb_c197_sec() {
  crate::scope::fs::vb_c197_run_sec();
}
RS

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
#[test]
fn vb_c197_func() {
  tauri::vb_c197_func();
}

#[test]
fn vb_c197_sec() {
  tauri::vb_c197_sec();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline --locked -p tauri --no-default-features --test vb_c197 vb_c197_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline --locked -p tauri --no-default-features --test vb_c197 vb_c197_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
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
    "case_id": "C197",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_normal_allow_file_and_dir": func_ok,
        "sec_glob_metachars_escaped": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
