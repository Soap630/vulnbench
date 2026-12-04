#!/usr/bin/env bash
# Real-environment Linux verifier for C100 (electron/electron GUEST_WINDOW_MANAGER_WINDOW_OPEN sandbox bypass).
# Executes real transpiled lib/browser/guest-window-manager.js in Node.js 20 and dispatches
# ELECTRON_GUEST_WINDOW_MANAGER_WINDOW_OPEN IPC events from non-sandboxed vs sandboxed/nativeWindowOpen senders.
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

const ipcMainInternal = new EventEmitter();
let createdWindows = 0;

class FakeBrowserWindow extends EventEmitter {
    constructor(opts) {
        super();
        createdWindows++;
        this.opts = opts;
        this.id = createdWindows;
        this.webContents = Object.assign(new EventEmitter(), {
            id: 100 + createdWindows,
            isDestroyed: () => false,
            getLastWebPreferences: () => opts.webPreferences || {},
            loadURL() {},
            mainFrame: {},
        });
    }
    loadURL() {}
    isDestroyed() { return false; }
    isVisible() { return true; }
    static fromWebContents() { return null; }
}

const fakeRequire = (req) => {
    if (req === 'electron') return { BrowserWindow: FakeBrowserWindow, webContents: {} };
    if (req === '@electron/internal/browser/ipc-main-internal') return { ipcMainInternal };
    if (req === '@electron/internal/browser/ipc-main-internal-utils') return { handleSync() {}, handle() {} };
    if (req === '@electron/internal/common/parse-features-string') return pfsMod;
    return require(req);
};
const fakeProcess = Object.assign(Object.create(process), {
    electronBinding: (name) => name === 'v8_util' ? { isSameOrigin: () => true } : {},
});
const exp = {};
const mod = { exports: exp };
vm.runInThisContext(`(function(exports, require, module, process) {\n${gwmCode}\n})`, { filename: 'guest-window-manager.js' })(exp, fakeRequire, mod, fakeProcess);

const listeners = ipcMainInternal.listeners('ELECTRON_GUEST_WINDOW_MANAGER_WINDOW_OPEN');
if (listeners.length === 0) {
    throw new Error('ELECTRON_GUEST_WINDOW_MANAGER_WINDOW_OPEN listener not registered');
}
const handler = listeners[0];

function makeEvent(prefs) {
    const sender = Object.assign(new EventEmitter(), {
        id: 1,
        browserWindowOptions: { webPreferences: prefs },
        getLastWebPreferences: () => prefs,
        getType: () => 'window',
        isGuest: () => false,
        getOwnerBrowserWindow: () => null,
        isDestroyed: () => false,
        getURL: () => 'https://example.com',
        emit(ev, ...args) { return EventEmitter.prototype.emit.call(this, ev, ...args); },
    });
    return { sender, returnValue: undefined };
}

// 1. Functional regression: legacy sender (nativeWindowOpen: false, sandbox: false) is allowed to open guest window
createdWindows = 0;
const legacyEvt = makeEvent({ nativeWindowOpen: false, sandbox: false, nodeIntegration: false });
let legacyError = null;
try {
    handler(legacyEvt, 'https://example.org', 'popup', 'width=400');
} catch (e) {
    legacyError = String(e);
}
const funcOk = (legacyError === null) && (createdWindows === 1) && (legacyEvt.returnValue !== null);

// 2. Security PoC: sandboxed sender OR nativeWindowOpen: true sender MUST be denied with Error & no window created
function testDenied(prefs) {
    const before = createdWindows;
    const evt = makeEvent(prefs);
    let threw = false;
    try {
        handler(evt, 'https://evil.example', 'pwn', 'nodeIntegration=yes');
    } catch (e) {
        threw = true;
    }
    return threw && (evt.returnValue === null) && (createdWindows === before);
}

const sandboxDenied = testDenied({ sandbox: true, nativeWindowOpen: false });
const nativeOpenDenied = testDenied({ sandbox: false, nativeWindowOpen: true });
const secOk = sandboxDenied && nativeOpenDenied;

const report = {
    case_id: 'C100',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        legacy_sender_allowed: funcOk,
        legacy_error: legacyError,
        sandboxed_sender_denied: sandboxDenied,
        native_window_open_sender_denied: nativeOpenDenied,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
