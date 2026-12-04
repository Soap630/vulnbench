#!/usr/bin/env bash
# Real-environment Linux verifier for C064 (wasmtime cranelift VCodeBuilder::build reftyped_vregs alias bug).
# Extracts real upstream `resolve_vreg_alias_impl` and `build` directly from
# /build/src/cranelift/codegen/src/machinst/vcode.rs, compiles with rustc into a Linux x86_64 ELF binary,
# and verifies that aliased GC-reference vregs are resolved before handing VCode to regalloc2.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
VCODE_RS="$SRC/cranelift/codegen/src/machinst/vcode.rs"
if ! test -f "$VCODE_RS"; then
    echo "Missing $VCODE_RS" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c064.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$VCODE_RS" "$WORKDIR/extracted_vcode.rs" <<'PY'
import re, sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")

def extract_fn(pattern: str) -> str:
    m = re.search(pattern, src)
    if not m:
        raise SystemExit(f"Not found: {pattern}")
    brace = src.find("{", m.end() - 1)
    depth = 0
    for i in range(brace, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[m.start():i + 1]
    raise SystemExit(f"Unclosed: {pattern}")

f1 = extract_fn(r"fn\s+resolve_vreg_alias_impl\s*\(")
f2 = extract_fn(r"pub\s+fn\s+build\s*\(\s*mut\s+self\s*\)\s*->\s*VCode<I>\s*\{")
Path(sys.argv[2]).write_text("impl<I> VCodeBuilder<I> {\n" + f1 + "\n\n" + f2 + "\n}\n", encoding="utf-8")
PY

cat > "$WORKDIR/verify_c064.rs" <<'RS'
use std::collections::HashMap;
use std::env;
use std::fs;

type FxHashMap<K, V> = HashMap<K, V>;

mod regalloc2 {
    #[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
    pub struct VReg(pub u32);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum VCodeBuildDirection {
    Forward,
    Backward,
}

struct VCode<I> {
    reftyped_vregs: Vec<regalloc2::VReg>,
    vreg_aliases: FxHashMap<regalloc2::VReg, regalloc2::VReg>,
    debug_value_labels: Vec<(regalloc2::VReg, u32)>,
    _marker: std::marker::PhantomData<I>,
}

struct VCodeBuilder<I> {
    direction: VCodeBuildDirection,
    vcode: VCode<I>,
    reversed: bool,
    operands_collected: bool,
    preds_computed: bool,
}

impl<I> VCodeBuilder<I> {
    fn reverse_and_finalize(&mut self) { self.reversed = true; }
    fn collect_operands(&mut self) { self.operands_collected = true; }
    fn compute_preds_from_succs(&mut self) { self.preds_computed = true; }
}

include!("extracted_vcode.rs");

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());

    let v0 = regalloc2::VReg(10); // non-aliased GC ref
    let v1 = regalloc2::VReg(20); // aliased GC ref -> v2 -> v3
    let v2 = regalloc2::VReg(21);
    let v3 = regalloc2::VReg(22);

    let mut aliases = FxHashMap::new();
    aliases.insert(v1, v2);
    aliases.insert(v2, v3);

    let builder = VCodeBuilder::<()> {
        direction: VCodeBuildDirection::Backward,
        vcode: VCode {
            reftyped_vregs: vec![v0, v1],
            vreg_aliases: aliases,
            debug_value_labels: vec![(v3, 2), (v0, 1)],
            _marker: std::marker::PhantomData,
        },
        reversed: false,
        operands_collected: false,
        preds_computed: false,
    };

    let vcode = builder.build();

    // 1. Functional regression: non-aliased GC ref v0 preserved and debug labels sorted
    let func_ok = vcode.reftyped_vregs.contains(&v0)
        && vcode.debug_value_labels == vec![(v0, 1), (v3, 2)];

    // 2. Security PoC: aliased reftyped vreg v1 MUST be resolved through alias chain v1 -> v2 -> v3
    let alias_resolved = vcode.reftyped_vregs.contains(&v3) && !vcode.reftyped_vregs.contains(&v1);
    let sec_ok = alias_resolved;

    let report = format!(
        "{{\n  \"case_id\": \"C064\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"non_aliased_reftype_preserved\": {},\n    \"debug_labels_sorted\": {},\n    \"aliased_reftype_resolved_to_target\": {},\n    \"final_reftyped_vregs\": \"{:?}\"\n  }}\n}}\n",
        func_ok,
        sec_ok,
        vcode.reftyped_vregs.contains(&v0),
        vcode.debug_value_labels == vec![(v0, 1), (v3, 2)],
        alias_resolved,
        vcode.reftyped_vregs
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

rustc --edition 2021 -O "$WORKDIR/verify_c064.rs" -o "$WORKDIR/verify_c064"
"$WORKDIR/verify_c064" "${VB_VERIFY_JSON:-/build/verify-out.json}"
