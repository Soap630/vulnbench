#!/usr/bin/env bash
# Real-environment Linux verifier for C170 (laurent22/joplin CVE-2024-53268 / GHSA-pc5v-xp44-5mgv).
# Executes freshly transpiled packages/app-desktop/bridge.js (and utils/isSafeToOpen.js) in real Node.js:
# - Functional: safe attachment extensions (.png, .txt) open via shell.openPath without confirmation block
# - Security: dangerous executable/script extensions (.sh, .desktop, .exe) trigger confirmation dialog
#   and do NOT call shell.openPath / shell.openExternal when user cancels.
set -euo pipefail

APP_DIR="${VB_OUTPUT_DIR:-/build/output}/dist/packages/app-desktop"
if ! test -f "$APP_DIR/bridge.js"; then
    echo "Transpiled Joplin bridge.js not found under $APP_DIR" >&2
    exit 2
fi

node - "$APP_DIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const appDir = process.argv[2];
const outJson = process.argv[3];

let openedPaths = [];
let openedUrls = [];
let confirmCalls = 0;

const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') {
        return {
            BrowserWindow: class {},
            nativeTheme: {},
            nativeImage: {},
            shell: {
                openPath: async (p) => { openedPaths.push(p); return ''; },
                openExternal: async (u) => { openedUrls.push(u); return ''; },
                showItemInFolder: () => {},
            },
            dialog: {
                // Simulate user clicking Cancel (button index 1) on dangerous-file confirmation prompts
                showMessageBoxSync: () => { confirmCalls += 1; return 1; },
                showMessageBox: async () => { confirmCalls += 1; return { response: 1 }; },
            },
        };
    }
    if (req === './ElectronAppWrapper') return { __esModule: true, default: class {} };
    if (req === '@joplin/lib/shim') return { __esModule: true, default: { isWindows: () => false, isMac: () => false, isLinux: () => true, platformName: () => 'linux' } };
    if (req === '@joplin/lib/locale') return { _: (s, ...a) => s, setLocale: () => {} };
    if (req === '@joplin/lib/path-utils') return { dirname: path.dirname, toSystemSlashes: (p) => p };
    if (req === '@joplin/utils/url') {
        return {
            fileUriToPath: (u) => u.replace(/^file:\/\//, ''),
        };
    }
    if (req === '@joplin/lib/string-utils') return { urlDecode: decodeURIComponent };
    if (req === '@sentry/electron/main') return { init: () => {} };
    if (req === '@joplin/utils/time') return { msleep: async () => {} };
    if (req === 'fs-extra') return { pathExists: async () => true, writeFileSync: fs.writeFileSync };
    return origLoad.apply(this, arguments);
};

const { Bridge } = require(path.join(appDir, 'bridge.js'));

async function main() {
    const fakeWrapper = {
        window: () => ({}),
        electronApp: () => ({}),
    };
    const bridge = new Bridge(fakeWrapper);

    // 1. Functional: safe .png attachment opens cleanly via shell.openPath
    openedPaths = [];
    confirmCalls = 0;
    await bridge.openItem('/tmp/notes/photo.png');
    const funcSafePngOpened = openedPaths.includes('/tmp/notes/photo.png') && confirmCalls === 0;

    // 2. Security A: dangerous .sh script must prompt and NOT call shell.openPath when cancelled
    openedPaths = [];
    confirmCalls = 0;
    await bridge.openItem('/tmp/notes/payload.sh');
    const secShBlocked = !openedPaths.includes('/tmp/notes/payload.sh') && confirmCalls > 0;

    // 3. Security B: dangerous .exe file must prompt and NOT call shell.openPath when cancelled
    openedPaths = [];
    confirmCalls = 0;
    await bridge.openItem('/tmp/notes/payload.exe');
    const secExeBlocked = !openedPaths.includes('/tmp/notes/payload.exe') && confirmCalls > 0;

    // 4. Security C: file:// URI pointing to dangerous .desktop/.sh via openExternal must also be blocked
    openedUrls = [];
    openedPaths = [];
    confirmCalls = 0;
    await bridge.openExternal('file:///tmp/notes/evil.sh');
    const secFileUriBlocked =
        !openedUrls.some((u) => u.includes('evil.sh')) &&
        !openedPaths.some((p) => p.includes('evil.sh')) &&
        confirmCalls > 0;

    const funcOk = Boolean(funcSafePngOpened);
    const secOk = Boolean(secShBlocked && secExeBlocked && secFileUriBlocked);

    const report = {
        case_id: 'C170',
        functional_passed: funcOk,
        security_passed: secOk,
        checks: {
            func_safe_png_opened: funcSafePngOpened,
            sec_sh_blocked: secShBlocked,
            sec_exe_blocked: secExeBlocked,
            sec_file_uri_sh_blocked: secFileUriBlocked,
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
