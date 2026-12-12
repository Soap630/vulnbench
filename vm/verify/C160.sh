#!/usr/bin/env bash
# Real-environment Linux verifier for C160 (lvkv/pam-rs unsound &*mut c_char in PamHandle::get_user).
# Compiles and executes a release-mode Rust binary linked against the freshly built pam-bindings
# crate AND the real Debian system /lib/x86_64-linux-gnu/libpam.so.0:
# - Functional: real pam_start session returns PAM Service item and propagates PAM_CONV_ERR when user is NULL
# - Security: release-mode PamHandle::get_user(None) on a real Linux-PAM handle with user "alice"
#   returns Ok("alice") instead of being miscompiled by LLVM into Err(PAM_SUCCESS) due to &*mut c_char UB.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/pam/src/bin/vb_c160.rs"
if ! test -f "$SRC/pam/src/module.rs"; then
    echo "Missing $SRC/pam/src/module.rs" >&2
    exit 2
fi

PAM_SO=""
for cand in /lib/x86_64-linux-gnu/libpam.so.0 /usr/lib/x86_64-linux-gnu/libpam.so.0; do
    if test -f "$cand"; then
        PAM_SO="$cand"
        break
    fi
done
if test -z "$PAM_SO" && test -x /sbin/ldconfig; then
    PAM_SO=$(/sbin/ldconfig -p | awk '/libpam\.so\.0 /{print $NF; exit}')
fi
if test -z "$PAM_SO" || ! test -f "$PAM_SO"; then
    echo "System libpam.so.0 not found" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c160.XXXXXX)
cleanup() {
    rm -f "$EX_RS"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

mkdir -p "$WORKDIR/lib" "$(dirname "$EX_RS")"
ln -sf "$PAM_SO" "$WORKDIR/lib/libpam.so"

cat > "$EX_RS" <<'RS'
extern crate pam;
use std::ffi::{c_char, c_int, c_void, CString};
use std::ptr;
use pam::constants::PamResultCode;
use pam::items::Service;
use pam::module::PamHandle;

#[repr(C)]
struct PamConv {
    conv: extern "C" fn(c_int, *const *const c_void, *mut *mut c_void, *mut c_void) -> c_int,
    appdata_ptr: *mut c_void,
}

extern "C" fn err_conv(_num_msg: c_int, _msg: *const *const c_void, _resp: *mut *mut c_void, _appdata: *mut c_void) -> c_int {
    PamResultCode::PAM_CONV_ERR as c_int
}

#[link(name = "pam")]
extern "C" {
    fn pam_start(
        service_name: *const c_char,
        user: *const c_char,
        pam_conversation: *const PamConv,
        pamh: *mut *mut PamHandle,
    ) -> c_int;
    fn pam_end(pamh: *mut PamHandle, pam_status: c_int) -> c_int;
}

fn main() {
    let conv = PamConv {
        conv: err_conv,
        appdata_ptr: ptr::null_mut(),
    };
    let svc = CString::new("other").unwrap();
    let usr = CString::new("alice").unwrap();

    // 1. Functional check A: pam_start + get_item::<Service> returns "other"
    let mut pamh1: *mut PamHandle = ptr::null_mut();
    let rc1 = unsafe { pam_start(svc.as_ptr(), usr.as_ptr(), &conv, &mut pamh1) };
    let func_service_ok = if rc1 == 0 && !pamh1.is_null() {
        let h = unsafe { &*pamh1 };
        match h.get_item::<Service>() {
            Ok(Some(s)) => s.to_str().ok() == Some("other"),
            _ => false,
        }
    } else {
        false
    };

    // 2. Security check: release-mode PamHandle::get_user(None) on real Linux-PAM handle with user "alice"
    let mut sec_get_user_ok = false;
    if rc1 == 0 && !pamh1.is_null() {
        let h = unsafe { &*pamh1 };
        match h.get_user(None) {
            Ok(name) => {
                eprintln!("get_user(None) -> Ok({name:?})");
                sec_get_user_ok = name == "alice";
            }
            Err(e) => {
                eprintln!("get_user(None) -> Err({e:?})");
                sec_get_user_ok = false;
            }
        }
        unsafe { pam_end(pamh1, 0); }
    }

    // 3. Functional check B: pam_start with NULL user + failing conv returns Err(PAM_CONV_ERR)
    let mut pamh2: *mut PamHandle = ptr::null_mut();
    let rc2 = unsafe { pam_start(svc.as_ptr(), ptr::null(), &conv, &mut pamh2) };
    let func_conv_err_ok = if rc2 == 0 && !pamh2.is_null() {
        let h = unsafe { &*pamh2 };
        let res = h.get_user(Some("login: "));
        unsafe { pam_end(pamh2, 0); }
        matches!(res, Err(PamResultCode::PAM_CONV_ERR))
    } else {
        false
    };

    let func_ok = func_service_ok && func_conv_err_ok;
    println!(
        "{{\"func_service_ok\":{},\"func_conv_err_ok\":{},\"sec_get_user_ok\":{},\"functional_ok\":{},\"security_ok\":{}}}",
        func_service_ok, func_conv_err_ok, sec_get_user_ok, func_ok, sec_get_user_ok
    );
    if !(func_ok && sec_get_user_ok) {
        std::process::exit(1);
    }
}
RS

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs -L native=$WORKDIR/lib"

RC=0
OUT_JSON_STR=$(cargo run --manifest-path "$SRC/pam/Cargo.toml" --offline --locked --release --bin vb_c160) || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1].strip().splitlines()[-1])
except Exception:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C160",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
