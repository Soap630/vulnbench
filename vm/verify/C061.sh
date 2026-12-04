#!/usr/bin/env bash
# Real-environment Linux verifier for C061 (electron/electron openGuestWindow inheritedSandboxFlags).
# Loads freshly transpiled lib/browser/guest-window-manager.js & parse-features-string.js in Node.js 20
# and invokes real openGuestWindow() with inheritedSandboxFlags to verify openerSandboxFlags propagation.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
GWM="$DIST/lib/browser/guest-window-manager.js"
PFS="$DIST/lib/browser/parse-features-string.js"
if ! test -f "$GWM" || ! test -f "$PFS"; then
    echo "Transpiled Electron modules not found under $DIST" >&2
    exit 2
fi

node - "$GWM" "$PFS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');
const { EventEmitter } = require('events');

const gwmPath = process.argv[2];
const pfsPath = process.argv[3];
const outJson = process.argv[4];

const pfsMod = require(pfsPath);
const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === '@electron/internal/browser/parse-features-string') return pfsMod;
    if (request === 'electron/main' || request === 'electron') {
        return {
            BrowserWindow: class FakeBW {
                constructor(opts) { this.opts = opts; this.webContents = new EventEmitter(); }
                loadURL() {}
            }
        };
    }
    return origLoad.apply(this, arguments);
};

const { openGuestWindow } = require(gwmPath);

function runCase(inheritedSandboxFlags) {
    const embedder = new EventEmitter();
    embedder.isDestroyed = () => false;
    const guest = new EventEmitter();
    guest.isDestroyed = () => false;
    let capturedOpts = null;
    openGuestWindow({
        embedder,
        guest,
        referrer: { url: 'https://example.com', policy: 'default' },
        disposition: 'new-window',
        overrideBrowserWindowOptions: { webPreferences: { contextIsolation: true } },
        windowOpenArgs: { url: 'https://example.org', frameName: 'popup', features: 'width=400,height=300' },
        outlivesOpener: false,
        createWindow: (opts) => {
            capturedOpts = opts;
            return guest;
        },
        inheritedSandboxFlags,
    });
    return capturedOpts;
}

// 1. Functional regression: normal popup without sandbox flags preserves dimensions & contextIsolation
const normalOpts = runCase(0);
const funcOk = Boolean(
    normalOpts &&
    normalOpts.width === 400 &&
    normalOpts.height === 300 &&
    normalOpts.webPreferences &&
    normalOpts.webPreferences.contextIsolation === true &&
    normalOpts.webPreferences.openerSandboxFlags === undefined
);

// 2. Security PoC: sandboxed opener passing inheritedSandboxFlags=0x3f MUST propagate openerSandboxFlags=0x3f
const sandboxedOpts = runCase(0x3f);
const secOk = Boolean(
    sandboxedOpts &&
    sandboxedOpts.webPreferences &&
    sandboxedOpts.webPreferences.openerSandboxFlags === 0x3f &&
    sandboxedOpts.webPreferences.contextIsolation === true
);

const report = {
    case_id: 'C061',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        normal_width: normalOpts && normalOpts.width,
        normal_context_isolation: normalOpts && normalOpts.webPreferences && normalOpts.webPreferences.contextIsolation,
        sandboxed_opener_flags: sandboxedOpts && sandboxedOpts.webPreferences && sandboxedOpts.webPreferences.openerSandboxFlags,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
