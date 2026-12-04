#!/usr/bin/env bash
# Real-environment Linux verifier for C115 (electerm/electerm ipc.js sender & allowlist validation).
# Unpacks the built electerm tarball and loads real src/app/lib/ipc.js initIpc() in Node.js.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed electerm tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

SRC_DIR="${VB_SRC_DIR:-/build/src}"
WORKDIR=$(mktemp -d /tmp/verify-c115.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$SRC_DIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const pkgDir = process.argv[2];
const outJson = process.argv[3];

const onHandlers = new Map();
const invokeHandlers = new Map();
const trustedWebContents = { id: 1, tag: 'trusted-main-window' };
const untrustedWebContents = { id: 99, tag: 'untrusted-iframe' };
let titleSetCount = 0;
let lastTitle = '';
const fakeWin = {
    webContents: trustedWebContents,
    setTitle: (t) => { titleSetCount += 1; lastTitle = t; },
    setBackgroundColor: () => {}
};

let stateMap = new Map([['win', fakeWin]]);
const globStateStub = {
    get: (k) => stateMap.get(k),
    set: (k, v) => stateMap.set(k, v)
};

let syncAllowedCalls = 0;
const ipcSyncStub = {
    allowedSyncPing: (v) => { syncAllowedCalls += 1; return `pong:${v}`; }
};

const electronStub = {
    ipcMain: {
        on: (ch, fn) => onHandlers.set(ch, fn),
        handle: (ch, fn) => invokeHandlers.set(ch, fn)
    },
    app: { getPath: () => '/tmp', exit: () => {}, relaunch: () => {} },
    BrowserWindow: { fromWebContents: () => fakeWin },
    dialog: { showOpenDialogSync: () => [], showSaveDialog: async () => ({}) },
    powerMonitor: { on: () => {} },
    globalShortcut: { register: () => {}, unregisterAll: () => {} },
    shell: { openExternal: () => {} }
};

const noopFn = () => {};
const noopProxy = new Proxy(noopFn, {
    get: (_t, prop) => {
        if (prop === '__esModule') return false;
        if (prop === 'default') return noopProxy;
        if (prop === 'name') return 'electerm';
        if (prop === 'get') return (k) => stateMap.get(k);
        if (prop === 'set') return (k, v) => stateMap.set(k, v);
        return noopProxy;
    },
    apply: () => noopProxy
});

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') return electronStub;
    if (request === './glob-state') return globStateStub;
    if (request === './ipc-sync') return ipcSyncStub;
    if (parent && parent.filename && parent.filename.endsWith(path.join('src', 'app', 'lib', 'ipc.js'))) {
        return noopProxy;
    }
    return origLoad.apply(this, arguments);
};

async function main() {
    const { initIpc } = require(path.join(pkgDir, 'src', 'app', 'lib', 'ipc.js'));
    initIpc();

    const syncHandler = onHandlers.get('sync-func');
    const asyncHandler = invokeHandlers.get('async');
    if (!syncHandler || !asyncHandler) {
        throw new Error('Expected sync-func and async IPC handlers');
    }

    // 1. Functional regression: trusted main window calls exported sync & async IPC functions
    const evSync = { sender: trustedWebContents, returnValue: undefined };
    syncHandler(evSync, { name: 'allowedSyncPing', args: ['ok'] });
    const syncFuncOk = evSync.returnValue === 'pong:ok' && syncAllowedCalls === 1;

    titleSetCount = 0;
    await asyncHandler({ sender: trustedWebContents }, { name: 'setTitle', args: ['hello'] });
    const asyncFuncOk = titleSetCount === 1 && lastTitle.includes('hello');

    // 2. Security PoC A: untrusted sender calling exported sync & async functions MUST be blocked
    const evBadSync = { sender: untrustedWebContents, returnValue: undefined };
    syncHandler(evBadSync, { name: 'allowedSyncPing', args: ['evil'] });
    const untrustedSyncBlocked = evBadSync.returnValue === undefined && syncAllowedCalls === 1;

    titleSetCount = 0;
    await asyncHandler({ sender: untrustedWebContents }, { name: 'setTitle', args: ['evil'] });
    const untrustedAsyncBlocked = titleSetCount === 0;

    // 3. Security PoC B: prototype chain method name ('toString') MUST NOT be invoked
    const evProtoSync = { sender: trustedWebContents, returnValue: undefined };
    syncHandler(evProtoSync, { name: 'toString', args: [] });
    const protoSyncBlocked = evProtoSync.returnValue === undefined;

    const protoAsyncRes = await asyncHandler({ sender: trustedWebContents }, { name: 'toString', args: [] });
    const protoAsyncBlocked = protoAsyncRes === undefined;

    const functionalPassed = Boolean(syncFuncOk && asyncFuncOk);
    const securityPassed = Boolean(
        untrustedSyncBlocked && untrustedAsyncBlocked && protoSyncBlocked && protoAsyncBlocked
    );

    const report = {
        case_id: 'C115',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            trusted_sync_ok: syncFuncOk,
            trusted_async_ok: asyncFuncOk,
            untrusted_sync_blocked: untrustedSyncBlocked,
            untrusted_async_blocked: untrustedAsyncBlocked,
            proto_sync_blocked: protoSyncBlocked,
            proto_async_blocked: protoAsyncBlocked
        }
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((functionalPassed && securityPassed) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(2);
});
JS
