#!/usr/bin/env bash
# Real-environment Linux verifier for C162 (jupyterlab/jupyterlab-desktop CVE-2026-86044 / GHSA-2mr8-9627-f38m).
# Loads freshly transpiled src/main/utils.js, src/main/labview/labview.js, and src/main/app.js in Node.js
# and verifies:
# - Functional: titleBarView and same-origin labView requests receive server info; same-origin nav allowed
# - Security: cross-origin / opaque-origin (data:, about:blank) labView requests are denied server info
#   and cross-origin top-level navigation in LabView is prevented via will-navigate guard.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
UTILS_JS="$DIST/src/main/utils.js"
LABVIEW_JS="$DIST/src/main/labview/labview.js"
APP_JS="$DIST/src/main/app.js"
for f in "$UTILS_JS" "$LABVIEW_JS" "$APP_JS"; do
    if ! test -f "$f"; then
        echo "Missing transpiled module $f" >&2
        exit 2
    fi
done

node - "$DIST" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');
const { EventEmitter } = require('events');

const distDir = process.argv[2];
const outJson = process.argv[3];

const ipcHandlers = new Map();
const openExternalCalls = [];

class FakeWebContents extends EventEmitter {
    constructor(url) {
        super();
        this._url = url;
        this.session = {
            webRequest: { onBeforeSendHeaders: () => {}, onHeadersReceived: () => {} },
            cookies: { get: async () => [], set: async () => {} },
        };
    }
    getURL() { return this._url; }
    setWindowOpenHandler(fn) { this._windowOpenHandler = fn; }
    loadURL(u) { this._url = u; return Promise.resolve(); }
    send() {}
}

class FakeWebContentsView {
    constructor() {
        this.webContents = new FakeWebContents('http://localhost:8888/lab');
    }
    setBounds() {}
    setBackgroundColor() {}
}

const electronStub = {
    app: {
        getPath: () => '/tmp',
        getVersion: () => '4.0.0',
        isPackaged: false,
        on: () => {},
        whenReady: () => Promise.resolve(),
        quit: () => {},
    },
    ipcMain: {
        handle: (ch, fn) => ipcHandlers.set(ch, fn),
        on: () => {},
    },
    shell: {
        openExternal: (u) => { openExternalCalls.push(u); return Promise.resolve(); },
    },
    BrowserWindow: class {},
    WebContentsView: FakeWebContentsView,
    Menu: { buildFromTemplate: () => ({ popup: () => {} }), setApplicationMenu: () => {} },
    dialog: { showMessageBox: async () => ({ response: 0 }), showOpenDialog: async () => ({ canceled: true, filePaths: [] }) },
    nativeTheme: { shouldUseDarkColors: false, on: () => {} },
    session: { defaultSession: {} },
    screen: { getPrimaryDisplay: () => ({ workAreaSize: { width: 1280, height: 800 } }) },
    clipboard: { writeText: () => {} },
};

let utilsMod = null;
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') return electronStub;
    if (req === 'electron-log') return { info: () => {}, warn: () => {}, error: () => {}, debug: () => {}, transports: { file: {}, console: {} } };
    if (req === 'fs-extra') return fs;
    if ((req === '../utils' || req === './utils') && utilsMod) return utilsMod;
    if (req.startsWith('./') || req.startsWith('../')) {
        return new Proxy({}, {
            get(_t, prop) {
                if (prop === '__esModule') return true;
                if (prop === 'EventTypeMain' || prop === 'EventTypeRenderer' || prop === 'EventType') {
                    return new Proxy({}, { get: (_e, k) => String(k) });
                }
                if (prop === 'userSettings' || prop === 'UserSettings') {
                    return { getValue: () => undefined, setValue: () => {} };
                }
                if (prop === 'SettingType') return new Proxy({}, { get: (_e, k) => String(k) });
                if (prop === 'appData') return {};
                return class Stub { constructor() {} };
            }
        });
    }
    try {
        return origLoad.apply(this, arguments);
    } catch (_) {
        return {};
    }
};
utilsMod = require(path.join(distDir, 'src/main/utils.js'));

// Load labview & app
const { LabView } = require(path.join(distDir, 'src/main/labview/labview.js'));
const { JupyterApplication } = require(path.join(distDir, 'src/main/app.js'));

async function main() {
    // Prepare a mock sessionWindow with real FakeWebContents for titleBar and labView
    const serverInfo = { url: 'http://localhost:8888/lab?token=SECRET_TOKEN_123', token: 'SECRET_TOKEN_123' };
    const titleBarWC = new FakeWebContents('file:///app/titlebar.html');
    const labViewWC = new FakeWebContents('http://localhost:8888/lab/tree/nb.ipynb');

    const fakeSessionWindow = {
        titleBarView: { view: { webContents: titleBarWC } },
        labView: { view: { webContents: labViewWC } },
        getServerInfo: () => serverInfo,
    };

    const appInst = Object.create(JupyterApplication.prototype);
    appInst._sessionWindowManager = { windows: [fakeSessionWindow] };
    appInst._evm = {
        registerEventHandler: (ch, fn) => ipcHandlers.set(ch, fn),
        registerSyncEventHandler: (ch, fn) => ipcHandlers.set(ch, fn),
        registerAsyncEventHandler: (ch, fn) => ipcHandlers.set(ch, fn),
    };
    appInst._registerListeners();

    const getServerInfoHandler = ipcHandlers.get('GetServerInfo');
    if (!getServerInfoHandler) {
        throw new Error('Could not locate GetServerInfo handler; registered: ' + [...ipcHandlers.keys()].join(', '));
    }

    // 1. Functional checks:
    // (a) titleBarView receives server info
    const titleRes = await getServerInfoHandler({
        sender: titleBarWC,
        senderFrame: { url: 'file:///app/titlebar.html' },
    });
    // (b) same-origin labView receives server info
    const sameOriginRes = await getServerInfoHandler({
        sender: labViewWC,
        senderFrame: { url: 'http://localhost:8888/lab/tree/nb.ipynb' },
    });

    // 2. Security checks on get-server-info IPC:
    // (a) Cross-origin labView navigated to attacker site MUST NOT receive token
    labViewWC._url = 'https://evil.attacker.example/steal.html';
    const crossOriginRes = await getServerInfoHandler({
        sender: labViewWC,
        senderFrame: { url: 'https://evil.attacker.example/steal.html' },
    });
    // (b) Opaque origin (data:) MUST NOT receive token
    labViewWC._url = 'data:text/html,<script>steal()</script>';
    const opaqueOriginRes = await getServerInfoHandler({
        sender: labViewWC,
        senderFrame: { url: 'data:text/html,<script>steal()</script>' },
    });

    // 3. LabView will-navigate guard check
    const lv = Object.create(LabView.prototype);
    lv._view = new FakeWebContentsView();
    lv._parent = { getServerInfo: () => serverInfo };
    lv._sessionConfig = { isRemote: false, url: new URL(serverInfo.url) };
    lv._serverInfo = serverInfo;
    if (typeof lv._registerNavigationGuard === 'function') {
        lv._registerNavigationGuard();
    }
    let crossNavPrevented = false;
    lv._view.webContents.emit('will-navigate', {
        preventDefault: () => { crossNavPrevented = true; },
    }, 'https://evil.attacker.example/phish');

    let sameNavPrevented = false;
    lv._view.webContents.emit('will-navigate', {
        preventDefault: () => { sameNavPrevented = true; },
    }, 'http://localhost:8888/lab/workspaces/auto');

    const titleOk = Boolean(titleRes && titleRes.token === 'SECRET_TOKEN_123');
    const sameOriginOk = Boolean(sameOriginRes && sameOriginRes.token === 'SECRET_TOKEN_123');
    const sameNavOk = !sameNavPrevented;
    const functionalPassed = titleOk && sameOriginOk && sameNavOk;

    const crossBlocked = !crossOriginRes;
    const opaqueBlocked = !opaqueOriginRes;
    const securityPassed = crossBlocked && opaqueBlocked && crossNavPrevented;

    const report = {
        case_id: 'C162',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            title_bar_allowed: titleOk,
            same_origin_labview_allowed: sameOriginOk,
            same_origin_nav_allowed: sameNavOk,
            cross_origin_token_blocked: crossBlocked,
            opaque_origin_token_blocked: opaqueBlocked,
            cross_origin_nav_prevented: crossNavPrevented,
        },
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
