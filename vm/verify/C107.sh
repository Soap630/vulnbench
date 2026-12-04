#!/usr/bin/env bash
# Real-environment Linux verifier for C107 (wasmtime WASI link_at/rename_at cross-permission escalation).
# Extracts real upstream `link_at` and `rename_at` directly from /build/src/crates/wasi/src/filesystem.rs,
# compiles with rustc into a native Linux x86_64 ELF binary, and runs real filesystem hardlink/rename
# operations on a temp directory across matching vs mismatched (DirPerms, FilePerms) directories.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
FS_RS="$SRC/crates/wasi/src/filesystem.rs"
if ! test -f "$FS_RS"; then
    echo "Missing $FS_RS" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c107.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$FS_RS" "$WORKDIR/extracted_fs.rs" <<'PY'
import re, sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")

def extract_fn(name: str) -> str:
    m = re.search(rf"pub\(crate\)\s+async\s+fn\s+{name}\s*\(", src)
    if not m:
        raise SystemExit(f"fn {name} not found in filesystem.rs")
    brace = src.find("{", m.end())
    depth = 0
    for i in range(brace, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[m.start():i + 1]
    raise SystemExit(f"Unclosed fn {name}")

Path(sys.argv[2]).write_text("impl Dir {\n" + extract_fn("link_at") + "\n\n" + extract_fn("rename_at") + "\n}\n", encoding="utf-8")
PY

cat > "$WORKDIR/verify_c107.rs" <<'RS'
use std::env;
use std::fs;
use std::future::Future;
use std::path::PathBuf;
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll, RawWaker, RawWakerVTable, Waker};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DirPerms(pub u32);
impl DirPerms {
    pub const READ: DirPerms = DirPerms(1);
    pub const MUTATE: DirPerms = DirPerms(2);
    pub const ALL: DirPerms = DirPerms(3);
    pub fn contains(self, other: DirPerms) -> bool { (self.0 & other.0) == other.0 }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FilePerms(pub u32);
impl FilePerms {
    pub const READ: FilePerms = FilePerms(1);
    pub const WRITE: FilePerms = FilePerms(2);
    pub const ALL: FilePerms = FilePerms(3);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PathFlags(pub u32);
impl PathFlags {
    pub const EMPTY: PathFlags = PathFlags(0);
    pub const SYMLINK_FOLLOW: PathFlags = PathFlags(1);
    pub fn contains(self, other: PathFlags) -> bool { (self.0 & other.0) == other.0 }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCode {
    NotPermitted,
    Invalid,
    Io,
}

struct RealDir(PathBuf);
impl RealDir {
    fn hard_link(&self, old_path: &str, new_dir: &RealDir, new_path: &str) -> Result<(), ErrorCode> {
        fs::hard_link(self.0.join(old_path), new_dir.0.join(new_path)).map_err(|_| ErrorCode::Io)
    }
    fn rename(&self, old_path: &str, new_dir: &RealDir, new_path: &str) -> Result<(), ErrorCode> {
        fs::rename(self.0.join(old_path), new_dir.0.join(new_path)).map_err(|_| ErrorCode::Io)
    }
}

struct Dir {
    dir: Arc<RealDir>,
    perms: DirPerms,
    file_perms: FilePerms,
}

impl Dir {
    async fn run_blocking<F, R>(&self, f: F) -> R
    where
        F: FnOnce(&RealDir) -> R,
    {
        f(&self.dir)
    }
}

include!("extracted_fs.rs");

fn block_on<F: Future>(mut fut: F) -> F::Output {
    fn noop(_: *const ()) {}
    fn clone(p: *const ()) -> RawWaker { RawWaker::new(p, &VTABLE) }
    static VTABLE: RawWakerVTable = RawWakerVTable::new(clone, noop, noop, noop);
    let waker = unsafe { Waker::from_raw(RawWaker::new(std::ptr::null(), &VTABLE)) };
    let mut cx = Context::from_waker(&waker);
    let mut fut = unsafe { Pin::new_unchecked(&mut fut) };
    match fut.as_mut().poll(&mut cx) {
        Poll::Ready(v) => v,
        Poll::Pending => panic!("unexpected pending future"),
    }
}

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());
    let base = PathBuf::from(env::args().nth(2).expect("tmpdir arg"));
    let dir_a = base.join("a");
    let dir_b = base.join("b");
    let dir_ro_files = base.join("ro_files");
    fs::create_dir_all(&dir_a).unwrap();
    fs::create_dir_all(&dir_b).unwrap();
    fs::create_dir_all(&dir_ro_files).unwrap();
    fs::write(dir_a.join("f1.txt"), "hello").unwrap();
    fs::write(dir_a.join("f2.txt"), "world").unwrap();
    fs::write(dir_ro_files.join("secret.txt"), "readonly").unwrap();

    let d_rw1 = Dir { dir: Arc::new(RealDir(dir_a.clone())), perms: DirPerms::ALL, file_perms: FilePerms::ALL };
    let d_rw2 = Dir { dir: Arc::new(RealDir(dir_b.clone())), perms: DirPerms::ALL, file_perms: FilePerms::ALL };
    let d_ro_file = Dir { dir: Arc::new(RealDir(dir_ro_files.clone())), perms: DirPerms::ALL, file_perms: FilePerms::READ };

    // 1. Functional regression: same-permission link_at and rename_at succeed on real Linux filesystem
    let link_same_ok = block_on(d_rw1.link_at(PathFlags::EMPTY, "f1.txt".into(), &d_rw2, "f1_link.txt".into())).is_ok()
        && dir_b.join("f1_link.txt").is_file();
    let rename_same_ok = block_on(d_rw1.rename_at("f2.txt".into(), &d_rw2, "f2_moved.txt".into())).is_ok()
        && dir_b.join("f2_moved.txt").is_file();
    let func_ok = link_same_ok && rename_same_ok;

    // 2. Security PoC: linking or renaming from FilePerms::READ dir into FilePerms::ALL dir MUST fail with NotPermitted!
    let link_escalate_blocked = block_on(d_ro_file.link_at(PathFlags::EMPTY, "secret.txt".into(), &d_rw2, "esc_link.txt".into()))
        == Err(ErrorCode::NotPermitted)
        && !dir_b.join("esc_link.txt").exists();
    let rename_escalate_blocked = block_on(d_ro_file.rename_at("secret.txt".into(), &d_rw2, "esc_moved.txt".into()))
        == Err(ErrorCode::NotPermitted)
        && !dir_b.join("esc_moved.txt").exists();
    let sec_ok = link_escalate_blocked && rename_escalate_blocked;

    let report = format!(
        "{{\n  \"case_id\": \"C107\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"same_perms_link_ok\": {},\n    \"same_perms_rename_ok\": {},\n    \"cross_perms_link_blocked\": {},\n    \"cross_perms_rename_blocked\": {}\n  }}\n}}\n",
        func_ok, sec_ok, link_same_ok, rename_same_ok, link_escalate_blocked, rename_escalate_blocked
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

rustc --edition 2021 -O "$WORKDIR/verify_c107.rs" -o "$WORKDIR/verify_c107"
"$WORKDIR/verify_c107" "${VB_VERIFY_JSON:-/build/verify-out.json}" "$WORKDIR/fsroot"
