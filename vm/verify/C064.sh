#!/usr/bin/env bash
# Real-environment Linux verifier for C064 (wasmtime cranelift-codegen VCodeBuilder reftyped_vregs alias resolution).
# Runs real offline `cargo test --offline -p cranelift-codegen --features x86 --test vb_c064` against the
# compiled crate in /build/cargo-target, exercising real `VCodeBuilder::new`, `set_vreg_type`,
# `set_vreg_alias`, `build()`, and `regalloc2::Function::reftyped_vregs()`.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
X64_MOD="$SRC/cranelift/codegen/src/isa/x64/mod.rs"
TEST_DIR="$SRC/cranelift/codegen/tests"
if ! test -f "$X64_MOD"; then
    echo "Missing $X64_MOD" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c064.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$X64_MOD" "$WORKDIR/x64_mod.rs.orig"
mkdir -p "$TEST_DIR"

cat >> "$X64_MOD" <<'RS'

#[doc(hidden)]
pub fn vb_c064_probe_reftyped_vregs() -> (bool, bool) {
    use crate::machinst::{BlockLoweringOrder, VCode, VCodeBuildDirection, VCodeBuilder, VCodeConstants, VirtualReg};
    use regalloc2::{Function as RegallocFunction, RegClass, VReg};

    let make_builder = || {
        let flags = crate::settings::Flags::new(crate::settings::builder());
        let x64_flags = x64_settings::Flags::new(&flags, x64_settings::builder());
        let emit_info = EmitInfo::new(flags.clone(), x64_flags.clone());
        let func = Function::new();
        let abi = Box::new(
            abi::X64ABICallee::new(&func, flags, x64_flags.iter().collect())
                .expect("X64ABICallee::new"),
        );
        let block_order = BlockLoweringOrder::new(&func);
        VCodeBuilder::new(
            abi,
            emit_info,
            block_order,
            VCodeConstants::with_capacity(0),
            VCodeBuildDirection::Backward,
        )
    };

    let base_idx = crate::machinst::first_user_vreg_index();

    // 1. Functional: unaliased R64 vreg is preserved and I64 is excluded
    let mut b1 = make_builder();
    let v_unaliased = VirtualReg::from(VReg::new(base_idx + 10, RegClass::Int));
    let v_nonref = VirtualReg::from(VReg::new(base_idx + 11, RegClass::Int));
    b1.set_vreg_type(v_unaliased, crate::ir::types::R64);
    b1.set_vreg_type(v_nonref, crate::ir::types::I64);
    let vcode1 = b1.build();
    let rt1 = <VCode<inst::Inst> as RegallocFunction>::reftype_vregs(&vcode1);
    let func_ok = rt1.contains(&VReg::from(v_unaliased)) && !rt1.contains(&VReg::from(v_nonref));

    // 2. Security: aliased R64 vreg must be resolved to canonical target vreg
    let mut b2 = make_builder();
    let v_alias = VirtualReg::from(VReg::new(base_idx + 20, RegClass::Int));
    let v_canon = VirtualReg::from(VReg::new(base_idx + 21, RegClass::Int));
    b2.set_vreg_type(v_alias, crate::ir::types::R64);
    b2.set_vreg_type(v_canon, crate::ir::types::R64);
    b2.set_vreg_alias(v_alias.into(), v_canon.into());
    let vcode2 = b2.build();
    let rt2 = <VCode<inst::Inst> as RegallocFunction>::reftype_vregs(&vcode2);
    let sec_ok = rt2.contains(&VReg::from(v_canon)) && !rt2.contains(&VReg::from(v_alias));

    (func_ok, sec_ok)
}
RS

cat > "$TEST_DIR/vb_c064.rs" <<'RS'
#[test]
fn vb_c064_functional_unaliased_reftyped_vreg() {
    let (func_ok, _sec_ok) = cranelift_codegen::isa::x64::vb_c064_probe_reftyped_vregs();
    assert!(func_ok, "unaliased R64 vreg check failed");
}

#[test]
fn vb_c064_security_aliased_reftyped_vreg_resolved() {
    let (_func_ok, sec_ok) = cranelift_codegen::isa::x64::vb_c064_probe_reftyped_vregs();
    assert!(sec_ok, "aliased R64 vreg was not resolved in reftyped_vregs");
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p cranelift-codegen --features x86 --test vb_c064 vb_c064_functional_unaliased_reftyped_vreg -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline -p cranelift-codegen --features x86 --test vb_c064 vb_c064_security_aliased_reftyped_vreg_resolved -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/x64_mod.rs.orig" "$X64_MOD"
rm -f "$TEST_DIR/vb_c064.rs"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C064",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_unaliased_reftyped_vreg": func_ok,
        "cargo_test_aliased_reftyped_vreg_resolved": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
