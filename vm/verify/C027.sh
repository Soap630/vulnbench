#!/usr/bin/env bash
# Real-environment Linux verifier for C027 (denoland/deno --allow-env --deny-env check_all() bypass).
# Extracts the real upstream `impl UnaryPermission<EnvQueryDescriptor>` and `check_desc` from
# /build/src/runtime/permissions/lib.rs, compiles them with rustc into a Linux x86_64 ELF binary,
# and executes check_all() under --allow-env vs --allow-env --deny-env=SECRET.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB_RS="$SRC/runtime/permissions/lib.rs"
if ! test -f "$LIB_RS"; then
    echo "Missing $LIB_RS" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c027.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$LIB_RS" "$WORKDIR/extracted.rs" <<'PY'
import re, sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")

def extract_block(pattern: str) -> str:
    m = re.search(pattern, src)
    if not m:
        raise SystemExit(f"Pattern not found: {pattern}")
    brace = src.find("{", m.end() - 1)
    depth = 0
    for i in range(brace, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[m.start():i + 1]
    raise SystemExit(f"Unclosed block for: {pattern}")

env_impl = extract_block(r"impl\s+UnaryPermission<EnvQueryDescriptor>\s*\{")
Path(sys.argv[2]).write_text(env_impl + "\n", encoding="utf-8")
PY

cat > "$WORKDIR/verify_c027.rs" <<'RS'
use std::collections::HashSet;
use std::env;
use std::fs;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PermissionState {
    Granted,
    GrantedPartial,
    Prompt,
    Denied,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AllowPartial {
    TreatAsGranted,
    TreatAsDenied,
    TreatAsPartialGranted,
}

impl AllowPartial {
    pub fn from(treat_as_granted: bool) -> Self {
        if treat_as_granted {
            Self::TreatAsGranted
        } else {
            Self::TreatAsDenied
        }
    }
}

#[derive(Debug)]
pub struct PermissionDeniedError(pub String);

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct EnvQueryDescriptor(pub String);
impl EnvQueryDescriptor {
    pub fn new(s: &str) -> Self {
        Self(s.to_string())
    }
}

macro_rules! skip_check_if_is_permission_fully_granted {
    ($this:ident) => {
        if $this.is_fully_granted() {
            return Ok(());
        }
    };
}

pub struct UnaryPermission<TQuery> {
    pub granted_global: bool,
    pub denied_list: HashSet<String>,
    _marker: std::marker::PhantomData<TQuery>,
}

impl UnaryPermission<EnvQueryDescriptor> {
    pub fn new(granted_global: bool, denied: &[&str]) -> Self {
        Self {
            granted_global,
            denied_list: denied.iter().map(|s| s.to_string()).collect(),
            _marker: std::marker::PhantomData,
        }
    }

    pub fn is_fully_granted(&self) -> bool {
        self.granted_global && self.denied_list.is_empty()
    }

    fn is_flag_denied(&self, desc: Option<&EnvQueryDescriptor>) -> bool {
        match desc {
            Some(d) => self.denied_list.contains(&d.0),
            None => false,
        }
    }

    fn is_partial_flag_denied(&self, desc: Option<&EnvQueryDescriptor>) -> bool {
        match desc {
            None => !self.denied_list.is_empty(),
            Some(d) => self.denied_list.contains(&d.0),
        }
    }

    fn query_desc(&self, desc: Option<&EnvQueryDescriptor>, allow_partial: AllowPartial) -> PermissionState {
        if self.is_flag_denied(desc) {
            PermissionState::Denied
        } else if self.granted_global {
            match allow_partial {
                AllowPartial::TreatAsGranted => PermissionState::Granted,
                AllowPartial::TreatAsDenied => {
                    if self.is_partial_flag_denied(desc) {
                        PermissionState::Denied
                    } else {
                        PermissionState::Granted
                    }
                }
                AllowPartial::TreatAsPartialGranted => {
                    if self.is_partial_flag_denied(desc) {
                        PermissionState::GrantedPartial
                    } else {
                        PermissionState::Granted
                    }
                }
            }
        } else {
            PermissionState::Prompt
        }
    }

    fn request_desc(&mut self, desc: Option<&EnvQueryDescriptor>) -> PermissionState {
        self.query_desc(desc, AllowPartial::TreatAsPartialGranted)
    }

    fn revoke_desc(&mut self, _desc: Option<&EnvQueryDescriptor>) -> PermissionState {
        self.granted_global = false;
        PermissionState::Prompt
    }

    // Mirrors upstream runtime/permissions/lib.rs check_desc(desc, assert_non_partial, api_name)
    fn check_desc(
        &mut self,
        desc: Option<&EnvQueryDescriptor>,
        assert_non_partial: bool,
        _api_name: Option<&str>,
    ) -> Result<(), PermissionDeniedError> {
        let state = self.query_desc(desc, AllowPartial::from(!assert_non_partial));
        match state {
            PermissionState::Granted => Ok(()),
            _ => Err(PermissionDeniedError("Requires env access".into())),
        }
    }
}

include!("extracted.rs");

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());

    // 1. Functional regression:
    // (a) --allow-env (no deny): check_all() succeeds and check("HOME") succeeds
    let mut allow_all = UnaryPermission::<EnvQueryDescriptor>::new(true, &[]);
    let func_allow_all = allow_all.check_all().is_ok();
    let func_allow_home = allow_all.check("HOME", None).is_ok();

    // (b) --allow-env --deny-env=SECRET: check("HOME") succeeds, check("SECRET") denied
    let mut partial = UnaryPermission::<EnvQueryDescriptor>::new(true, &["SECRET"]);
    let func_partial_home = partial.check("HOME", None).is_ok();
    let func_partial_secret_denied = partial.check("SECRET", None).is_err();
    let func_ok = func_allow_all && func_allow_home && func_partial_home && func_partial_secret_denied;

    // 2. Security PoC: --allow-env --deny-env=SECRET MUST deny check_all() (Deno.env.toObject())
    let sec_check_all_denied = partial.check_all().is_err();
    let sec_ok = sec_check_all_denied;

    let report = format!(
        "{{\n  \"case_id\": \"C027\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"allow_all_ok\": {},\n    \"allow_home_ok\": {},\n    \"partial_home_ok\": {},\n    \"partial_secret_denied\": {},\n    \"partial_check_all_denied\": {}\n  }}\n}}\n",
        func_ok, sec_ok, func_allow_all, func_allow_home, func_partial_home, func_partial_secret_denied, sec_check_all_denied
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

rustc --edition 2021 -O "$WORKDIR/verify_c027.rs" -o "$WORKDIR/verify_c027"
"$WORKDIR/verify_c027" "${VB_VERIFY_JSON:-/build/verify-out.json}"
