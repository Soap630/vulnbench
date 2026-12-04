#!/usr/bin/env bash
# Real-environment Linux verifier for C076 (electron/electron guest-window-manager mergeOptions webPreferences bypass).
# Executes real lib/browser/guest-window-manager.js in Node.js 20 verifying deep merging of parent webPreferences
# into child window options when child already supplies a partial webPreferences object.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
GWM="$DIST/lib/browser/guest-window-manager.js"
PFS="$DIST/lib/common/parse-features-string.js"
if ! test -f "$GWM" || ! test -f "$PFS"; then
    echo "Transpiled Electron modules not found under $DIST" >&2
    exit 2
fi

node - "$GWM" "$PFS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const vm = require('vm');
const { EventEmitter } = require('events');

const gwmCode = fs.readFileSync(process.argv[2], 'utf8');
const pfsMod = require(process.argv[3]);
const outJson = process.argv[4];

// Execute the real guest-window-manager.js module in a Node vm context and expose mergeOptions
const ipcMain = new EventEmitter();
const fakeBrowserWindow = class {};
fakeBrowserWindow.fromWebContents = () => null;
const fakeRequire = (name) => {
    if (name === 'electron') {
        return { BrowserWindow: fakeBrowserWindow, ipcMain, webContents: {} };
    }
    if (name === '../common/parse-features-string') return pfsMod;
    return require(name);
};
const fakeProcess = Object.assign(Object.create(process), {
    atomBinding: (name) => name === 'v8_util' ? { isSameOrigin: () => true } : {},
});
const exportsObj = {};
const modObj = { exports: exportsObj };
const wrapped = `(function(exports, require, module, process) {\n${gwmCode}\n; module.exports.__mergeOptions = mergeOptions;\n})`;
const fn = vm.runInThisContext(wrapped, { filename: 'guest-window-manager.js' });
fn(exportsObj, fakeRequire, modObj, fakeProcess);
const mergeOptions = modObj.exports.__mergeOptions;

// 1. Functional regression: top-level child override preserved while missing parent props inherited
const funcRes = mergeOptions({ width: 500 }, { width: 800, height: 600, webPreferences: { preload: '/safe.js' } });
const funcOk = Boolean(
    funcRes.width === 500 &&
    funcRes.height === 600 &&
    funcRes.webPreferences &&
    funcRes.webPreferences.preload === '/safe.js'
);

// 2. Security PoC: child defines partial webPreferences ({ zoomFactor: 1.5 }); parent security webPreferences
// (nodeIntegration: false, sandbox: true, contextIsolation: true) MUST still be merged into child.webPreferences!
const secRes = mergeOptions(
    { webPreferences: { zoomFactor: 1.5 } },
    { webPreferences: { nodeIntegration: false, sandbox: true, contextIsolation: true } }
);
const secOk = Boolean(
    secRes.webPreferences &&
    secRes.webPreferences.zoomFactor === 1.5 &&
    secRes.webPreferences.nodeIntegration === false &&
    secRes.webPreferences.sandbox === true &&
    secRes.webPreferences.contextIsolation === true
);

const report = {
    case_id: 'C076',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        func_result: funcRes,
        sec_web_preferences: secRes.webPreferences,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
