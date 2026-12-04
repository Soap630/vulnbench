#!/usr/bin/env bash
# Real-environment Linux verifier for C081 (electron/electron nodeIntegrationInWorker privilege escalation).
# Loads freshly transpiled lib/browser/guest-window-manager.js & guest-view-manager.js in Node.js 20
# and invokes real makeWebPreferences() to verify nodeIntegrationInWorker: false inheritance from embedder.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
SRC="${VB_SRC_DIR:-/build/src}"
GWM="$DIST/lib/browser/guest-window-manager.js"
GVM="$DIST/lib/browser/guest-view-manager.js"
PFS="$DIST/lib/browser/parse-features-string.js"
if ! test -f "$GWM" || ! test -f "$GVM" || ! test -f "$PFS"; then
    echo "Transpiled Electron modules not found under $DIST" >&2
    exit 2
fi

node - "$GWM" "$GVM" "$PFS" "$SRC/shell/browser/web_contents_preferences.cc" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const vm = require('vm');
const Module = require('module');
const { EventEmitter } = require('events');

const gwmPath = process.argv[2];
const gvmPath = process.argv[3];
const pfsPath = process.argv[4];
const prefsCcPath = process.argv[5];
const outJson = process.argv[6];

const pfsMod = require(pfsPath);
const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === '@electron/internal/browser/parse-features-string') return pfsMod;
    if (request === 'electron/main' || request === 'electron') {
        return { BrowserWindow: class {}, webContents: {} };
    }
    return origLoad.apply(this, arguments);
};

// 1. Test real exported makeWebPreferences in guest-window-manager.js
const gwm = require(gwmPath);
const parentPrefs = {
    contextIsolation: true,
    nodeIntegration: false,
    nodeIntegrationInWorker: false,
    sandbox: true,
};
const fakeEmbedder = {
    zoomFactor: 1.0,
    getLastWebPreferences: () => parentPrefs,
};

// Functional: normal non-security preference passes through and nodeIntegration: false is inherited
const gwmNormal = gwm.makeWebPreferences({
    embedder: fakeEmbedder,
    insecureParsedWebPreferences: { spellcheck: true },
});
const gwmFuncOk = Boolean(gwmNormal.spellcheck === true && gwmNormal.nodeIntegration === false && gwmNormal.contextIsolation === true);

// Security PoC: child popup tries to enable nodeIntegrationInWorker: true -> MUST be forced to false!
const gwmSec = gwm.makeWebPreferences({
    embedder: fakeEmbedder,
    insecureParsedWebPreferences: { nodeIntegrationInWorker: true, nodeIntegration: true },
});
const gwmSecOk = Boolean(gwmSec.nodeIntegrationInWorker === false && gwmSec.nodeIntegration === false);

// 2. Test real makeWebPreferences in guest-view-manager.js
const gvmCode = fs.readFileSync(gvmPath, 'utf8');
const fakeReq = (req) => {
    if (req === '@electron/internal/browser/parse-features-string') return pfsMod;
    if (req === '@electron/internal/browser/ipc-main-internal') return { ipcMainInternal: { on() {}, handle() {}, handleSync() {} } };
    if (req === '@electron/internal/browser/ipc-main-internal-utils') return { handleSync() {}, handle() {} };
    if (req === '@electron/internal/browser/web-view-events') return { webViewEvents: {} };
    if (req === '@electron/internal/common/ipc-messages') return { IPC_MESSAGES: {} };
    if (req === '@electron/internal/common/web-view-methods') return { syncMethods: new Set(), asyncMethods: new Set(), properties: new Set(), navigationHistorySyncMethods: new Set() };
    if (req === 'electron/main' || req === 'electron') return { webContents: {} };
    return require(req);
};
const fakeProc = Object.assign(Object.create(process), {
    _linkedBinding: () => ({ fileURLToFilePath: (p) => p }),
});
const gvmExp = {};
const gvmMod = { exports: gvmExp };
vm.runInThisContext(`(function(exports, require, module, process) {\n${gvmCode}\n; module.exports.__makeWebPreferences = makeWebPreferences;\n})`, { filename: 'guest-view-manager.js' })(gvmExp, fakeReq, gvmMod, fakeProc);
const gvmMake = gvmMod.exports.__makeWebPreferences;
const gvmSec = gvmMake(fakeEmbedder, { webpreferences: 'nodeIntegrationInWorker=yes,nodeIntegration=yes' });
const gvmSecOk = Boolean(gvmSec.nodeIntegrationInWorker === false && gvmSec.nodeIntegration === false);

// 3. Verify C++ web_contents_preferences.cc exports kNodeIntegrationInWorker into GetLastWebPreferences dict
const ccSrc = fs.readFileSync(prefsCcPath, 'utf8');
const ccExportsWorker = ccSrc.includes('kNodeIntegrationInWorker');

const funcOk = gwmFuncOk;
const secOk = gwmSecOk && gvmSecOk && ccExportsWorker;

const report = {
    case_id: 'C081',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        gwm_normal_ok: gwmFuncOk,
        gwm_worker_enforced_false: gwmSecOk,
        gvm_worker_enforced_false: gvmSecOk,
        cc_exports_kNodeIntegrationInWorker: ccExportsWorker,
        gwm_sec_result: gwmSec,
        gvm_sec_result: gvmSec,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
