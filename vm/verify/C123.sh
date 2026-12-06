#!/usr/bin/env bash
# Real-environment Linux verifier for C123 (wasmi-labs/wasmi CVE-2024-28123).
# Compiles and executes real wasmi Wasm engine tests verifying normal Wasm execution
# and stack-limit overflow handling without panicking when calling with many params.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/crates/wasmi/src/engine/mod.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c123.XXXXXX)
trap 'cp "$WORKDIR/mod.rs.orig" "$TARGET_RS" 2>/dev/null || true; rm -rf "$WORKDIR"' EXIT

cp "$TARGET_RS" "$WORKDIR/mod.rs.orig"
cat >> "$TARGET_RS" <<'RS'

#[cfg(test)]
mod vb_c123_verify {
    use crate::{Config, Engine, Linker, Module, StackLimits, Store, Value};

    fn make_wasm_many_params(n_params: usize) -> Vec<u8> {
        // Minimal valid Wasm module: (module (func (export "f") (param i32 * n_params) (result i32) (local.get 0)))
        fn leb_u32(mut v: usize, out: &mut Vec<u8>) {
            loop {
                let mut byte = (v & 0x7f) as u8;
                v >>= 7;
                if v != 0 {
                    byte |= 0x80;
                }
                out.push(byte);
                if v == 0 {
                    break;
                }
            }
        }
        let mut wasm = vec![0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00];
        // Type section (id=1): 1 func type with n_params i32 -> 1 i32
        let mut sec1 = vec![0x01, 0x60];
        leb_u32(n_params, &mut sec1);
        sec1.extend(std::iter::repeat(0x7f).take(n_params));
        sec1.push(0x01);
        sec1.push(0x7f);
        wasm.push(0x01);
        leb_u32(sec1.len(), &mut wasm);
        wasm.extend(sec1);
        // Function section (id=3): 1 func of type 0
        wasm.extend([0x03, 0x02, 0x01, 0x00]);
        // Export section (id=7): export "f" func 0
        wasm.extend([0x07, 0x05, 0x01, 0x01, b'f', 0x00, 0x00]);
        // Code section (id=10): 1 body: 0 locals, local.get 0, end
        wasm.extend([0x0a, 0x06, 0x01, 0x04, 0x00, 0x20, 0x00, 0x0b]);
        wasm
    }

    #[test]
    fn vb_c123_functional_normal_call() {
        let engine = Engine::default();
        let wasm = make_wasm_many_params(2);
        let module = Module::new(&engine, &wasm[..]).expect("compile module");
        let mut store = Store::new(&engine, ());
        let linker = Linker::new(&engine);
        let inst = linker.instantiate(&mut store, &module).unwrap().start(&mut store).unwrap();
        let func = inst.get_func(&store, "f").unwrap();
        let mut results = [Value::I32(0)];
        func.call(&mut store, &[Value::I32(42), Value::I32(9)], &mut results).unwrap();
        assert_eq!(results[0].i32(), Some(42));
    }

    #[test]
    fn vb_c123_security_stack_reserve_no_panic() {
        // Initial stack capacity is small (16 values), max is 32; calling with 64 params exceeds
        // value stack limit and MUST return Err(StackOverflow), NOT panic inside extend().
        let limits = StackLimits::new(8, 16, 16).expect("stack limits");
        let mut config = Config::default();
        config.set_stack_limits(limits);
        let engine = Engine::new(&config);
        let n_params = 64;
        let wasm = make_wasm_many_params(n_params);
        let module = Module::new(&engine, &wasm[..]).expect("compile module");
        let mut store = Store::new(&engine, ());
        let linker = Linker::new(&engine);
        let inst = linker.instantiate(&mut store, &module).unwrap().start(&mut store).unwrap();
        let func = inst.get_func(&store, "f").unwrap();
        let params = vec![Value::I32(1); n_params];
        let outcome = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            let mut results = [Value::I32(0)];
            func.call(&mut store, &params, &mut results)
        }));
        match outcome {
            Err(_) => panic!("VULNERABLE: wasmi panicked instead of returning StackOverflow error"),
            Ok(Ok(_)) => panic!("Expected StackOverflow error for 64 params > 16 stack limit"),
            Ok(Err(_)) => {}
        }
    }
}
RS

FUNC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmi --lib vb_c123_functional_normal_call -- --nocapture >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmi --lib vb_c123_security_stack_reserve_no_panic -- --nocapture >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C123",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_wasm_call_ok": func_ok,
        "stack_overflow_graceful_error_no_panic": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
