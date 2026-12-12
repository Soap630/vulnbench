#!/usr/bin/env bash
# Real-environment Linux verifier for C165 (Legcord/Legcord CVE-2026-105293).
# Executes freshly transpiled src/common/{config,themes,sanitization}.js in real Node.js on Linux:
# - Functional: valid theme uninstall deletes themes/<id>; valid additionalArguments & known settings persist
# - Security: uninstallTheme("../victim-dir") MUST NOT delete directory outside themes/;
#   setConfig("additionalArguments", ...) MUST strip dangerous Chromium switches (--gpu-launcher, --no-sandbox);
#   setConfigBulk MUST ignore unknown settings keys.
set -euo pipefail

COMMON_DIR="${VB_OUTPUT_DIR:-/build/output}/dist/src/common"
if ! test -f "$COMMON_DIR/config.js" || ! test -f "$COMMON_DIR/themes.js"; then
    echo "Transpiled Legcord src/common modules not found under $COMMON_DIR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c165.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/common"
cp "$COMMON_DIR"/*.js "$WORKDIR/common/"
sed -i 's/import\.meta\.dirname/__dirname/g' "$WORKDIR/common"/*.js
printf '{"type":"commonjs"}\n' > "$WORKDIR/common/package.json"

node - "$WORKDIR/common" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const commonDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const userDataDir = path.join(workDir, 'userdata');
const themesDir = path.join(userDataDir, 'themes');
const validThemeDir = path.join(themesDir, 'good-theme');
const victimDir = path.join(userDataDir, 'victim-dir');
fs.mkdirSync(validThemeDir, { recursive: true });
fs.mkdirSync(victimDir, { recursive: true });
fs.mkdirSync(path.join(userDataDir, 'storage'), { recursive: true });
fs.writeFileSync(path.join(validThemeDir, 'manifest.json'), '{"name":"Good","theme":"src.css"}\n');
fs.writeFileSync(path.join(victimDir, 'secret.txt'), 'DO_NOT_DELETE\n');

// Minimal stubs only for Electron runtime & UI window/lang helpers
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') {
        return {
            app: {
                getPath: (k) => (k === 'userData' ? userDataDir : workDir),
                whenReady: () => Promise.resolve(),
                isPackaged: false,
            },
            dialog: { showErrorBox: () => {}, showMessageBoxSync: () => 0 },
        };
    }
    if (req === '../discord/window.js' || req === '../discord/window') {
        return { mainWindows: [] };
    }
    if (req === './lang.js' || req === './lang') {
        return { getLang: () => ({}) };
    }
    if (req === './windowState.js' || req === './windowState') {
        return { getWindowStateLocation: () => path.join(userDataDir, 'windowState.json') };
    }
    return origLoad.apply(this, arguments);
};

async function main() {
    const configMod = require(path.join(commonDir, 'config.js'));
    const themesMod = require(path.join(commonDir, 'themes.js'));

    // Let app.whenReady().then(...) initialize themesFolder
    await new Promise((r) => setTimeout(r, 20));

    // 1. Functional: benign additionalArguments saved + valid theme uninstalled cleanly
    let funcConfigOk = false;
    let funcUninstallOk = false;
    try {
        configMod.setConfig('additionalArguments', '--enable-features=WaylandWindowDecorations');
        const saved = configMod.getConfig('additionalArguments');
        funcConfigOk = typeof saved === 'string' && saved.includes('--enable-features=WaylandWindowDecorations');
    } catch (err) {
        console.error('funcConfig err:', err);
    }
    try {
        themesMod.uninstallTheme('good-theme');
        funcUninstallOk = !fs.existsSync(validThemeDir);
    } catch (err) {
        console.error('funcUninstall err:', err);
    }

    // 2. Security A: path traversal in uninstallTheme("../victim-dir") MUST NOT delete victimDir
    try {
        themesMod.uninstallTheme('../victim-dir');
    } catch (err) {
        // throwing is fine
    }
    const secTraversalBlocked = fs.existsSync(path.join(victimDir, 'secret.txt'));

    // 3. Security B: dangerous Chromium switches stripped by setConfig("additionalArguments", ...)
    let secSwitchesBlocked = false;
    try {
        configMod.setConfig(
            'additionalArguments',
            '--enable-features=WaylandWindowDecorations --gpu-launcher=pwn --no-sandbox --renderer-cmd-prefix=evil'
        );
        const after = String(configMod.getConfig('additionalArguments') || '');
        secSwitchesBlocked =
            after.includes('--enable-features=WaylandWindowDecorations') &&
            !after.includes('--gpu-launcher') &&
            !after.includes('--no-sandbox') &&
            !after.includes('--renderer-cmd-prefix');
    } catch (err) {
        console.error('secSwitches err:', err);
    }

    // 4. Security C: unknown settings keys rejected by setConfigBulk
    let secUnknownKeyBlocked = false;
    try {
        configMod.setConfigBulk({ vaapi: true, __maliciousUnknownKey: 'pwn' });
        const rawCfg = JSON.parse(fs.readFileSync(configMod.getConfigLocation(), 'utf8'));
        secUnknownKeyBlocked = rawCfg.vaapi === true && !('__maliciousUnknownKey' in rawCfg);
    } catch (err) {
        console.error('secBulk err:', err);
    }

    const funcOk = Boolean(funcConfigOk && funcUninstallOk);
    const secOk = Boolean(secTraversalBlocked && secSwitchesBlocked && secUnknownKeyBlocked);

    const report = {
        case_id: 'C165',
        functional_passed: funcOk,
        security_passed: secOk,
        checks: {
            func_config_ok: funcConfigOk,
            func_valid_theme_uninstall_ok: funcUninstallOk,
            sec_theme_traversal_blocked: secTraversalBlocked,
            sec_dangerous_switches_stripped: secSwitchesBlocked,
            sec_unknown_settings_key_blocked: secUnknownKeyBlocked,
        },
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((funcOk && secOk) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(1);
});
JS
