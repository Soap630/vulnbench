#!/usr/bin/env bash
# Real-environment Linux verifier for C088 (electron/electron select-bluetooth-device listenerCount off-by-one).
# Extracts the exact compiled default `select-bluetooth-device` listener registration from freshly transpiled
# lib/browser/api/web-contents.js and executes it on a real Node.js EventEmitter with 0 vs 1 user handlers.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
WC="$DIST/lib/browser/api/web-contents.js"
if ! test -f "$WC"; then
    echo "Transpiled web-contents.js not found at $WC" >&2
    exit 2
fi

node - "$WC" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const vm = require('vm');
const { EventEmitter } = require('events');

const src = fs.readFileSync(process.argv[2], 'utf8');
const outJson = process.argv[3];

// Extract the exact compiled `this.on('select-bluetooth-device', ...);` registration statement
const start = src.indexOf("this.on('select-bluetooth-device'");
if (start === -1) {
    throw new Error("select-bluetooth-device handler not found in transpiled web-contents.js");
}
let depth = 0;
let end = -1;
for (let i = src.indexOf('(', start); i < src.length; i++) {
    if (src[i] === '(') depth++;
    else if (src[i] === ')') {
        depth--;
        if (depth === 0) {
            end = i + 1;
            break;
        }
    }
}
const snippet = src.slice(start, end) + ';';
const registerDefaultHandler = vm.runInThisContext(`(function() { ${snippet} })`);

// 1. Functional regression: when app registers a custom select-bluetooth-device handler,
// the default handler must NOT cancel the request with callback('')
const wcWithApp = new EventEmitter();
registerDefaultHandler.call(wcWithApp);
let appSelected = null;
let defaultCanceled = false;
wcWithApp.on('select-bluetooth-device', (event, devices, callback) => {
    event.preventDefault();
    callback(devices[0].deviceId);
});
wcWithApp.emit('select-bluetooth-device', { preventDefault() {} }, [{ deviceId: 'dev-1' }], (id) => {
    if (id === '') defaultCanceled = true;
    else appSelected = id;
});
const funcOk = (appSelected === 'dev-1') && !defaultCanceled;

// 2. Security PoC: when NO app handler is registered (only Electron's own default listener exists),
// emitting select-bluetooth-device MUST call event.preventDefault() and callback('') to cancel pairing!
const wcNoApp = new EventEmitter();
registerDefaultHandler.call(wcNoApp);
let noAppPrevented = false;
let noAppCallbackArg = undefined;
wcNoApp.emit('select-bluetooth-device', {
    preventDefault() { noAppPrevented = true; }
}, [{ deviceId: 'secret-bt-device' }], (id) => {
    noAppCallbackArg = id;
});
const secOk = noAppPrevented && (noAppCallbackArg === '');

const report = {
    case_id: 'C088',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        app_handler_selected_device: appSelected,
        app_handler_not_canceled: !defaultCanceled,
        no_app_handler_prevented_default: noAppPrevented,
        no_app_handler_callback_empty: noAppCallbackArg === '',
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
