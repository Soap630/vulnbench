#!/usr/bin/env bash
# Real-environment Linux verifier for C112 (filips123/PWAsForFirefox desktop entry protocol newline injection).
# Compiles real upstream native/src/utils.rs and the exact protocol MimeType builder from
# native/src/integrations/implementation/linux.rs with rustc into a Linux x86_64 ELF binary.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
UTILS_RS="$SRC/native/src/utils.rs"
LINUX_RS="$SRC/native/src/integrations/implementation/linux.rs"
if ! test -f "$UTILS_RS" || ! test -f "$LINUX_RS"; then
    echo "Missing $UTILS_RS or $LINUX_RS" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c112.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$UTILS_RS" "$LINUX_RS" "$WORKDIR/extracted_utils.rs" "$WORKDIR/extracted_proto.rs" <<'PY'
import re, sys
from pathlib import Path

utils_src = Path(sys.argv[1]).read_text(encoding="utf-8")
linux_src = Path(sys.argv[2]).read_text(encoding="utf-8")

# Extract sanitize_string if present in native/src/utils.rs
m_san = re.search(r"pub\s+fn\s+sanitize_string\b[^{]*\{", utils_src)
if m_san:
    brace = utils_src.find("{", m_san.end() - 1)
    depth = 0
    for i in range(brace, len(utils_src)):
        if utils_src[i] == "{":
            depth += 1
        elif utils_src[i] == "}":
            depth -= 1
            if depth == 0:
                Path(sys.argv[3]).write_text(utils_src[m_san.start():i + 1] + "\n", encoding="utf-8")
                break
else:
    Path(sys.argv[3]).write_text("// sanitize_string absent on vulnerable base\n", encoding="utf-8")

# Extract the real protocols = args.site.config.enabled_protocol_handlers.iter().fold(...) expression
m_proto = re.search(r"protocols\s*=\s*(args\.site\.config\.enabled_protocol_handlers\.iter\(\)\.fold\()", linux_src)
if not m_proto:
    raise SystemExit("protocols fold expression not found in linux.rs")
start = m_proto.start(1)
paren = linux_src.find("(", m_proto.end(1) - 1)
depth = 0
for i in range(paren, len(linux_src)):
    if linux_src[i] == "(":
        depth += 1
    elif linux_src[i] == ")":
        depth -= 1
        if depth == 0:
            expr = linux_src[start:i + 1]
            Path(sys.argv[4]).write_text(expr + "\n", encoding="utf-8")
            break
PY

cat > "$WORKDIR/verify_c112.rs" <<'RS'
use std::env;
use std::fmt::Write as _;
use std::fs;

include!("extracted_utils.rs");

struct SiteConfig {
    enabled_protocol_handlers: Vec<String>,
}
struct Site {
    config: SiteConfig,
}
struct Args {
    site: Site,
}

fn build_protocols(handlers: &[&str]) -> String {
    let args = Args {
        site: Site {
            config: SiteConfig {
                enabled_protocol_handlers: handlers.iter().map(|s| s.to_string()).collect(),
            },
        },
    };
    let protocols: String = include!("extracted_proto.rs");
    protocols
}

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());

    // 1. Functional regression: normal protocol handlers format cleanly into MimeType
    let normal = build_protocols(&["web+demo", "mailto"]);
    let func_ok = normal == "x-scheme-handler/web+demo;x-scheme-handler/mailto;";

    // 2. Security PoC: protocol containing newline / CR / NUL injection MUST be stripped of control chars
    let injected = build_protocols(&["web+demo;\nExec=/bin/sh -c id\r\n"]);
    let has_ctrl = injected.chars().any(|c| c.is_control());
    let has_newline_exec = injected.contains('\n') || injected.contains('\r');
    let sec_ok = !has_ctrl && !has_newline_exec;

    let report = format!(
        "{{\n  \"case_id\": \"C112\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"normal_protocols\": {:?},\n    \"injected_protocols\": {:?},\n    \"control_chars_stripped\": {}\n  }}\n}}\n",
        func_ok, sec_ok, normal, injected, sec_ok
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

rustc --edition 2021 -O "$WORKDIR/verify_c112.rs" -o "$WORKDIR/verify_c112"
"$WORKDIR/verify_c112" "${VB_VERIFY_JSON:-/build/verify-out.json}"
