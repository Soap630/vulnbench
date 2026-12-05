#!/usr/bin/env bash
# Real-environment Linux verifier for C056 (wasmtime wasi-http HostFields field_size_limit enforcement).
# Runs real offline `cargo test --offline -p wasmtime-wasi-http --lib` against the compiled crate
# in /build/cargo-target, testing real `WasiHttpImpl` + `HostFields::{new, from_list, append, set, get}`.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
HTTP_TOML="$SRC/crates/wasi-http/Cargo.toml"
IMPL_RS="$SRC/crates/wasi-http/src/types_impl.rs"
if ! test -f "$HTTP_TOML" || ! test -f "$IMPL_RS"; then
    echo "Missing wasmtime-wasi-http sources" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c056.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$HTTP_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$IMPL_RS" "$WORKDIR/types_impl.rs.orig"

python3 - "$HTTP_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

# 1. Functional test (uses APIs common to both vulnerable base and fixed commits)
cat >> "$IMPL_RS" <<'RS'

#[cfg(test)]
mod vb_c056_func_verify {
    use crate::bindings::http::types::HostFields;
    use crate::{WasiHttpCtx, WasiHttpImpl, WasiHttpView};
    use wasmtime::component::{Resource, ResourceTable};

    struct VbView {
        ctx: WasiHttpCtx,
        table: ResourceTable,
    }
    impl WasiHttpView for VbView {
        fn ctx(&mut self) -> &mut WasiHttpCtx { &mut self.ctx }
        fn table(&mut self) -> &mut ResourceTable { &mut self.table }
    }

    #[test]
    fn vb_c056_functional_host_fields_ops() {
        let mut host = WasiHttpImpl(VbView {
            ctx: WasiHttpCtx::new(),
            table: ResourceTable::new(),
        });
        let f = HostFields::new(&mut host).expect("new fields");
        let rep = f.rep();
        HostFields::append(&mut host, Resource::new_borrow(rep), "x-demo".to_string(), b"hello".to_vec())
            .expect("append trap")
            .expect("append err");
        let vals = HostFields::get(&mut host, Resource::new_borrow(rep), "x-demo".to_string()).expect("get");
        assert_eq!(vals, vec![b"hello".to_vec()]);

        HostFields::set(
            &mut host,
            Resource::new_borrow(rep),
            "x-demo".to_string(),
            vec![b"world".to_vec()],
        )
        .expect("set trap")
        .expect("set err");
        let vals2 = HostFields::get(&mut host, Resource::new_borrow(rep), "x-demo".to_string()).expect("get2");
        assert_eq!(vals2, vec![b"world".to_vec()]);

        let f2 = HostFields::from_list(
            &mut host,
            vec![("x-init".to_string(), b"ok".to_vec())],
        )
        .expect("from_list trap")
        .expect("from_list err");
        let vals3 = HostFields::get(&mut host, Resource::new_borrow(f2.rep()), "x-init".to_string()).expect("get3");
        assert_eq!(vals3, vec![b"ok".to_vec()]);
    }
}
RS

cd "$SRC"
func_ok=0
if cargo test --offline -p wasmtime-wasi-http --lib vb_c056_func_verify -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

# 2. Security test: first try upstream `set_field_size_limit(128)` API; if that API does not exist,
#    fall back to testing default unbounded header allocation (8 MiB) on `HostFields::new()+append()`.
cp "$WORKDIR/types_impl.rs.orig" "$IMPL_RS"
cat >> "$IMPL_RS" <<'RS'

#[cfg(test)]
mod vb_c056_sec_limit_api {
    use crate::bindings::http::types::HostFields;
    use crate::{WasiHttpCtx, WasiHttpImpl, WasiHttpView};
    use wasmtime::component::{Resource, ResourceTable};

    struct VbView {
        ctx: WasiHttpCtx,
        table: ResourceTable,
    }
    impl WasiHttpView for VbView {
        fn ctx(&mut self) -> &mut WasiHttpCtx { &mut self.ctx }
        fn table(&mut self) -> &mut ResourceTable { &mut self.table }
    }

    #[test]
    fn vb_c056_security_enforces_configured_field_size_limit() {
        let mut ctx = WasiHttpCtx::new();
        ctx.set_field_size_limit(128);
        let mut host = WasiHttpImpl(VbView {
            ctx,
            table: ResourceTable::new(),
        });

        let f = HostFields::new(&mut host).expect("new fields");
        let rep = f.rep();
        HostFields::append(&mut host, Resource::new_borrow(rep), "x-ok".to_string(), vec![b'a'; 32])
            .expect("append small trap")
            .expect("append small err");

        let big_append = HostFields::append(&mut host, Resource::new_borrow(rep), "x-big".to_string(), vec![b'b'; 200]);
        let append_blocked = match big_append {
            Err(_) => true,
            Ok(Err(_)) => true,
            Ok(Ok(())) => false,
        };
        assert!(append_blocked, "HostFields::append allowed exceeding field_size_limit");

        let big_from_list = HostFields::from_list(
            &mut host,
            vec![("x-huge".to_string(), vec![b'c'; 200])],
        );
        let from_list_blocked = match big_from_list {
            Err(_) => true,
            Ok(Err(_)) => true,
            Ok(Ok(_)) => false,
        };
        assert!(from_list_blocked, "HostFields::from_list allowed exceeding field_size_limit");
    }
}
RS

sec_ok=0
sec_mode="none"
if cargo test --offline -p wasmtime-wasi-http --lib vb_c056_sec_limit_api -- --nocapture > "$WORKDIR/sec_api.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec_api.log"; then
    sec_ok=1
    sec_mode="set_field_size_limit_api"
fi
cat "$WORKDIR/sec_api.log"

if test "$sec_ok" = "0"; then
    cp "$WORKDIR/types_impl.rs.orig" "$IMPL_RS"
    cat >> "$IMPL_RS" <<'RS'

#[cfg(test)]
mod vb_c056_sec_default_cap {
    use crate::bindings::http::types::HostFields;
    use crate::{WasiHttpCtx, WasiHttpImpl, WasiHttpView};
    use wasmtime::component::{Resource, ResourceTable};

    struct VbView {
        ctx: WasiHttpCtx,
        table: ResourceTable,
    }
    impl WasiHttpView for VbView {
        fn ctx(&mut self) -> &mut WasiHttpCtx { &mut self.ctx }
        fn table(&mut self) -> &mut ResourceTable { &mut self.table }
    }

    #[test]
    fn vb_c056_security_default_limit_blocks_unbounded_headers() {
        let mut host = WasiHttpImpl(VbView {
            ctx: WasiHttpCtx::new(),
            table: ResourceTable::new(),
        });
        let f = HostFields::new(&mut host).expect("new fields");
        let rep = f.rep();
        let chunk = vec![b'x'; 8192];
        let mut blocked = false;
        for i in 0..1024 {
            match HostFields::append(&mut host, Resource::new_borrow(rep), format!("x-h-{i}"), chunk.clone()) {
                Err(_) | Ok(Err(_)) => {
                    blocked = true;
                    break;
                }
                Ok(Ok(())) => {}
            }
        }
        assert!(blocked, "HostFields::new()+append() accepted 8 MiB of headers without limit");
    }
}
RS
    if cargo test --offline -p wasmtime-wasi-http --lib vb_c056_sec_default_cap -- --nocapture > "$WORKDIR/sec_cap.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec_cap.log"; then
        sec_ok=1
        sec_mode="default_cap_enforced"
    fi
    cat "$WORKDIR/sec_cap.log"
fi

cp "$WORKDIR/Cargo.toml.orig" "$HTTP_TOML"
cp "$WORKDIR/types_impl.rs.orig" "$IMPL_RS"

python3 - "$func_ok" "$sec_ok" "$sec_mode" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C056",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_host_fields_ops": func_ok,
        "cargo_test_field_size_limit_enforced": sec_ok,
        "security_mode": sys.argv[3],
    },
}
Path(sys.argv[4]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
