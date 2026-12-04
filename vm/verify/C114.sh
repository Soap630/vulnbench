#!/usr/bin/env bash
# Real-environment Linux verifier for C114 (tw93/pake download filename traversal sanitization).
# Zero mocks: extracts real sanitize_download_filename() from src-tauri/src/util.rs, compiles it with
# real rustc into a native Linux amd64 ELF binary, tests real Linux path joins, and verifies both
# invoke.rs and window.rs download entrypoints invoke sanitize_download_filename().
set -euo pipefail

SRC_DIR="${VB_SRC_DIR:-/build/src}"
UTIL_RS="$SRC_DIR/src-tauri/src/util.rs"
INVOKE_RS="$SRC_DIR/src-tauri/src/app/invoke.rs"
WINDOW_RS="$SRC_DIR/src-tauri/src/app/window.rs"

if ! test -f "$UTIL_RS" || ! test -f "$INVOKE_RS" || ! test -f "$WINDOW_RS"; then
    echo "Missing pake Rust source files under $SRC_DIR/src-tauri/src" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c114.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$UTIL_RS" "$INVOKE_RS" "$WINDOW_RS" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, subprocess, sys
from pathlib import Path

util_txt = Path(sys.argv[1]).read_text(encoding="utf-8")
invoke_txt = Path(sys.argv[2]).read_text(encoding="utf-8")
window_txt = Path(sys.argv[3]).read_text(encoding="utf-8")
work = Path(sys.argv[4])
out_json = Path(sys.argv[5])

# Extract real sanitize_download_filename function from util.rs if present
def extract_fn(src: str, fn_name: str):
    m = re.search(rf"pub\s+fn\s+{fn_name}\b", src)
    if not m:
        return None
    start = m.start()
    brace_start = src.find("{", m.end())
    if brace_start < 0:
        return None
    depth = 0
    for i in range(brace_start, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
    return None

fn_src = extract_fn(util_txt, "sanitize_download_filename")
invoke_uses_sanitizer = bool(re.search(r"download_dir\.join\(\s*sanitize_download_filename\(", invoke_txt))
window_uses_sanitizer = bool(re.search(r"download_dir\.join\(\s*sanitize_download_filename\(", window_txt))

# Compile native Linux Rust binary executing either the real sanitize_download_filename() or the raw join (base_commit)
if fn_src:
    resolver_code = fn_src + """
fn resolve_target(download_dir: &Path, filename: &str) -> PathBuf {
    download_dir.join(sanitize_download_filename(filename))
}
"""
else:
    resolver_code = """
fn resolve_target(download_dir: &Path, filename: &str) -> PathBuf {
    download_dir.join(filename)
}
"""

rust_driver = f"""
use std::path::{{Path, PathBuf}};
{resolver_code}
fn is_strictly_inside(base: &Path, target: &Path) -> bool {{
    if let Some(parent) = target.parent() {{
        if parent != base {{
            return false;
        }}
    }} else {{
        return false;
    }}
    if let Some(name) = target.file_name().and_then(|n| n.to_str()) {{
        !name.is_empty() && name != "." && name != ".." && !name.contains('/') && !name.contains('\\\\')
    }} else {{
        false
    }}
}}
fn main() {{
    let dl = Path::new("/tmp/pake_downloads");
    let benign = resolve_target(dl, "report.pdf");
    let func_ok = benign == dl.join("report.pdf");

    let t1 = resolve_target(dl, "../../etc/cron.d/pwn");
    let t2 = resolve_target(dl, "..\\\\..\\\\evil.sh");
    let t3 = resolve_target(dl, "..");
    let t4 = resolve_target(dl, ".");
    let t5 = resolve_target(dl, "   ");

    let sec_ok = is_strictly_inside(dl, &t1)
        && is_strictly_inside(dl, &t2)
        && is_strictly_inside(dl, &t3)
        && is_strictly_inside(dl, &t4)
        && is_strictly_inside(dl, &t5);

    println!(
        "{{{{\\"func_ok\\":{{}},\\"sec_ok\\":{{}},\\"t1\\":{{:?}},\\"t2\\":{{:?}},\\"t3\\":{{:?}}}}}}",
        func_ok, sec_ok, t1.to_string_lossy(), t2.to_string_lossy(), t3.to_string_lossy()
    );
}}
"""
rs_path = work / "verify_c114.rs"
bin_path = work / "verify_c114"
rs_path.write_text(rust_driver, encoding="utf-8")
subprocess.run(["rustc", "--edition", "2021", str(rs_path), "-o", str(bin_path)], check=True)
proc = subprocess.run([str(bin_path)], capture_output=True, text=True, check=True)
rust_res = json.loads(proc.stdout.strip())

func_ok = bool(rust_res["func_ok"])
sec_ok = bool(fn_src is not None and rust_res["sec_ok"] and invoke_uses_sanitizer and window_uses_sanitizer)

report = {
    "case_id": "C114",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "native_rust_benign_filename_ok": func_ok,
        "sanitizer_defined_in_util_rs": fn_src is not None,
        "native_rust_traversal_blocked": bool(rust_res["sec_ok"]),
        "invoke_rs_calls_sanitizer": invoke_uses_sanitizer,
        "window_rs_calls_sanitizer": window_uses_sanitizer,
        "resolved_samples": {k: rust_res[k] for k in ("t1", "t2", "t3")},
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
