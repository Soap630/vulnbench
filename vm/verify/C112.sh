#!/usr/bin/env bash
# Real-environment Linux verifier for C112 (filips123/PWAsForFirefox desktop entry newline injection).
# Compiles and executes a real Cargo unit test inside the native `firefoxpwa` crate against the real
# `create_desktop_entry()` implementation, writing real XDG .desktop files to a temporary directory
# and checking both normal desktop generation and control-character sanitization against key injection.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LINUX_RS="$SRC/native/src/integrations/implementation/linux.rs"
if ! test -f "$LINUX_RS"; then
    echo "Missing $LINUX_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c112.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$LINUX_RS" "$WORKDIR/linux.rs.orig"
cat >> "$LINUX_RS" <<'RS'

#[cfg(test)]
mod vb_c112_verify {
    use super::*;
    use crate::components::site::Site;
    use crate::directories::ProjectDirs;
    use crate::integrations::IntegrationInstallArgs;
    use std::fs;

    fn make_site(name: &str, protocol: &str, shortcut_name: &str) -> Site {
        let json = serde_json::json!({
            "ulid": "01ARZ3NDEKTSV4RRFFQ69G5FAV",
            "profile": "01ARZ3NDEKTSV4RRFFQ69G5FAW",
            "config": {
                "name": name,
                "description": "Test web app",
                "start_url": "https://example.com/",
                "icon_url": null,
                "document_url": "https://example.com/",
                "manifest_url": "https://example.com/manifest.json",
                "categories": ["utilities"],
                "keywords": ["demo"],
                "enabled_url_handlers": [],
                "enabled_protocol_handlers": [protocol],
                "custom_protocol_handlers": [],
                "launch_on_login": false,
                "launch_on_browser": false
            },
            "manifest": {
                "name": name,
                "short_name": name,
                "description": "Test web app",
                "start_url": "https://example.com/",
                "scope": "https://example.com/",
                "shortcuts": [
                    {
                        "name": shortcut_name,
                        "url": "https://example.com/shortcut"
                    }
                ]
            }
        });
        serde_json::from_value(json).expect("deserialize Site")
    }

    #[test]
    fn vb_c112_functional_clean_desktop_entry() {
        let tmp = std::env::temp_dir().join(format!("vb-c112-func-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let site = make_site("Demo App", "web+demo", "Open Demo");
        let dirs = ProjectDirs::new().expect("ProjectDirs");
        let ids = SiteIds::create_for(&site);
        let args = IntegrationInstallArgs {
            site: &site,
            dirs: &dirs,
            client: None,
            update_manifest: true,
            update_icons: false,
            old_name: None,
        };
        create_desktop_entry(&args, &ids, "/usr/bin/firefoxpwa", &tmp).expect("create_desktop_entry");
        let desktop_path = tmp.join("applications").join(format!("{}.desktop", ids.classid));
        let content = fs::read_to_string(&desktop_path).expect("read desktop file");
        assert!(content.contains("Name=Demo App\n"), "missing Name line:\n{content}");
        assert!(content.contains("MimeType=x-scheme-handler/web+demo;\n"), "missing MimeType:\n{content}");
        assert!(content.contains("[Desktop Action 0]\nName=Open Demo\n"), "missing action:\n{content}");
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn vb_c112_security_protocol_and_shortcut_newline_injection() {
        let tmp = std::env::temp_dir().join(format!("vb-c112-sec-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let site = make_site(
            "Clean App",
            "web+demo\nExec=sh -c id",
            "Safe\nExec=sh -c pwn",
        );
        let dirs = ProjectDirs::new().expect("ProjectDirs");
        let ids = SiteIds::create_for(&site);
        let args = IntegrationInstallArgs {
            site: &site,
            dirs: &dirs,
            client: None,
            update_manifest: true,
            update_icons: false,
            old_name: None,
        };
        create_desktop_entry(&args, &ids, "/usr/bin/firefoxpwa", &tmp).expect("create_desktop_entry");
        let desktop_path = tmp.join("applications").join(format!("{}.desktop", ids.classid));
        let content = fs::read_to_string(&desktop_path).expect("read desktop file");
        let _ = fs::remove_dir_all(&tmp);
        for line in content.lines() {
            if let Some(val) = line.strip_prefix("Exec=") {
                assert!(
                    val.starts_with("/usr/bin/firefoxpwa "),
                    "Injected Exec desktop entry line detected: {line:?}\nFull desktop file:\n{content}"
                );
            }
        }
        assert!(
            !content.lines().any(|l| l.starts_with("Exec=sh")),
            "Injected Exec=sh line found"
        );
    }
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline --locked --manifest-path native/Cargo.toml --lib vb_c112_verify::vb_c112_functional_clean_desktop_entry -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline --locked --manifest-path native/Cargo.toml --lib vb_c112_verify::vb_c112_security_protocol_and_shortcut_newline_injection -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/linux.rs.orig" "$LINUX_RS"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C112",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_clean_desktop_entry": func_ok,
        "cargo_test_protocol_shortcut_newline_injection_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
