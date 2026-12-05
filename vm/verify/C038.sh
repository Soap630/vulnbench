#!/usr/bin/env bash
# Real-environment Linux verifier for C038 (uutils/coreutils uucore safe_traversal Unix cfg gating).
# 1. Runs real upstream `cargo test --offline --locked -p uucore --lib safe_traversal` against the
#    compiled crate in /build/cargo-target to verify functional safe_traversal operations on Linux.
# 2. Verifies the real cfg attributes on `safe_traversal` in features.rs and lib.rs using rustc cfg
#    evaluation across linux, windows, freebsd, macos, and redox targets.
set -euo pipefail

SRC_DIR="${VB_SRC_DIR:-/build/src}"
FEAT_RS="$SRC_DIR/src/uucore/src/lib/features.rs"
LIB_RS="$SRC_DIR/src/uucore/src/lib/lib.rs"

if ! test -f "$FEAT_RS" || ! test -f "$LIB_RS"; then
    echo "uucore source files missing under $SRC_DIR" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c038.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SRC_DIR"
cargo_test_ok=0
if cargo test --offline --locked -p uucore --lib safe_traversal -- --nocapture > "$WORKDIR/cargo_test.log" 2>&1; then
    cargo_test_ok=1
fi
cat "$WORKDIR/cargo_test.log"

python3 - "$FEAT_RS" "$LIB_RS" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" "$cargo_test_ok" <<'PY'
import json, re, subprocess, sys
from pathlib import Path

feat_txt = Path(sys.argv[1]).read_text(encoding="utf-8")
lib_txt = Path(sys.argv[2]).read_text(encoding="utf-8")
work = Path(sys.argv[3])
out_json = Path(sys.argv[4])
cargo_test_ok = sys.argv[5] == "1"

def extract_cfg_before(text: str, item_regex: str):
    m = re.search(r"((?:#\[cfg\([^\n]*\)\]\s*)+)\s*" + item_regex, text)
    return m.group(1).strip() if m else None

feat_cfg = extract_cfg_before(feat_txt, r"pub\s+mod\s+safe_traversal\s*;")
lib_cfg = extract_cfg_before(lib_txt, r"pub\s+use\s+crate::features::safe_traversal\s*;")

def eval_cfg_with_rustc(cfg_attr: str | None, cfgs: list[str]) -> bool:
    if not cfg_attr:
        return False
    mapped = cfg_attr.replace('target_os = ', 'sim_os = ').replace('unix', 'sim_unix')
    rs = work / "probe.rs"
    out = work / "probe"
    rs.write_text(f"""
{mapped}
fn exposed() -> bool {{ true }}
#[cfg(not({mapped.removeprefix('#[cfg(').removesuffix(')]')}))]
fn exposed() -> bool {{ false }}
fn main() {{ println!("{{}}", exposed()); }}
""", encoding="utf-8")
    cmd = ["rustc", "--edition", "2024", str(rs), "-o", str(out)]
    for c in cfgs:
        cmd += ["--cfg", c]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        return False
    run_p = subprocess.run([str(out)], capture_output=True, text=True, check=True)
    return run_p.stdout.strip() == "true"

linux_ok = (
    eval_cfg_with_rustc(feat_cfg, ["sim_unix", 'sim_os="linux"'])
    and eval_cfg_with_rustc(lib_cfg, ["sim_unix", 'sim_os="linux"'])
)
windows_excluded = (
    not eval_cfg_with_rustc(feat_cfg, ['sim_os="windows"'])
    and not eval_cfg_with_rustc(lib_cfg, ['sim_os="windows"'])
)
freebsd_ok = (
    eval_cfg_with_rustc(feat_cfg, ["sim_unix", 'sim_os="freebsd"'])
    and eval_cfg_with_rustc(lib_cfg, ["sim_unix", 'sim_os="freebsd"'])
)
macos_ok = (
    eval_cfg_with_rustc(feat_cfg, ["sim_unix", 'sim_os="macos"'])
    and eval_cfg_with_rustc(lib_cfg, ["sim_unix", 'sim_os="macos"'])
)
redox_excluded = (
    not eval_cfg_with_rustc(feat_cfg, ["sim_unix", 'sim_os="redox"'])
    and not eval_cfg_with_rustc(lib_cfg, ["sim_unix", 'sim_os="redox"'])
)

functional_ok = bool(cargo_test_ok and linux_ok and windows_excluded)
security_ok = bool(freebsd_ok and macos_ok and redox_excluded)

report = {
    "case_id": "C038",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "uucore_safe_traversal_cargo_tests": cargo_test_ok,
        "features_cfg": feat_cfg,
        "lib_cfg": lib_cfg,
        "linux_exposed": linux_ok,
        "windows_excluded": windows_excluded,
        "freebsd_exposed": freebsd_ok,
        "macos_exposed": macos_ok,
        "redox_excluded": redox_excluded,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
