#!/usr/bin/env bash
# Real-environment Linux verifier for C195 (Bruno Electron setWindowOpenHandler protocol validation).
# Loads real `packages/bruno-electron/src/index.js` in Node.js with lightweight Electron host stubs,
# fires the `app` `ready` handler, and invokes the registered `mainWindow.webContents.setWindowOpenHandler`:
# - Functional: `https://` and `http://` URLs call `shell.openExternal` and return `{ action: 'deny' }`
# - Security: `file:///etc/passwd`, `javascript:alert(1)`, `smb://evil/share/calc.exe`, and invalid URLs
#             are blocked without calling `shell.openExternal`.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
INDEX_JS="$SRC/packages/bruno-electron/src/index.js"
if ! test -f "$INDEX_JS"; then
    echo "Missing packages/bruno-electron/src/index.js under $SRC" >&2
    exit 2
fi

node - "$INDEX_JS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');
const path = require('path');

const indexJs = path.resolve(process.argv[2]);
const outJson = process.argv[3];

const appHandlers = {};
const openedExternal = [];
let windowOpenHandler = null;

class FakeBrowserWindow {
  constructor() {
    this._listeners = {};
    this.webContents = {
      on: () => {},
      setWindowOpenHandler: (fn) => {
        windowOpenHandler = fn;
      },
    };
  }
  maximize() {}
  isMaximized() { return false; }
  show() {}
  once() {}
  on(ev, fn) { this._listeners[ev] = fn; }
  loadURL() { return Promise.resolve(); }
}

const fakeElectron = {
  BrowserWindow: FakeBrowserWindow,
  app: {
    on: (ev, fn) => { appHandlers[ev] = fn; },
    quit: () => {},
  },
  Menu: {
    buildFromTemplate: () => ({}),
    setApplicationMenu: () => {},
  },
  ipcMain: {
    emit: () => {},
    on: () => {},
    handle: () => {},
  },
  shell: {
    openExternal: (url) => {
      openedExternal.push(String(url));
    },
  },
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === 'electron') return fakeElectron;
  if (request === 'electron-is-dev') return false;
  if (request === 'electron-util') return { setContentSecurityPolicy: () => {} };
  if (parent && parent.filename === indexJs) {
    if (request === './app/menu-template') return [];
    if (request === './app/collections') return { openCollection: () => {} };
    if (request === './store/last-opened-collections') return class { getAll() { return []; } };
    if (request === './ipc/network') return () => {};
    if (request === './ipc/collection') return () => {};
    if (request === './ipc/preferences') return () => {};
    if (request === './ipc/notifications') return () => {};
    if (request === './app/watcher') return class {};
    if (request === './utils/window') {
      return {
        loadWindowState: () => ({ maximized: false, x: 0, y: 0, width: 1000, height: 700 }),
        saveBounds: () => {},
        saveMaximized: () => {},
      };
    }
  }
  return origLoad.apply(this, arguments);
};

async function main() {
  const checks = {};
  let funcOk = false;
  let secOk = false;

  require(indexJs);
  if (typeof appHandlers.ready !== 'function') {
    throw new Error('app ready handler not registered');
  }
  await appHandlers.ready();
  if (typeof windowOpenHandler !== 'function') {
    throw new Error('setWindowOpenHandler not registered');
  }

  // Functional: http and https URLs must open externally and return { action: 'deny' }
  openedExternal.length = 0;
  const rHttps = windowOpenHandler({ url: 'https://docs.usebruno.com/guide' });
  const rHttp = windowOpenHandler({ url: 'http://example.org/docs' });
  checks.func_opened = [...openedExternal];
  checks.func_results = [rHttps, rHttp];
  funcOk =
    openedExternal.length === 2 &&
    openedExternal[0] === 'https://docs.usebruno.com/guide' &&
    openedExternal[1] === 'http://example.org/docs' &&
    rHttps && rHttps.action === 'deny' &&
    rHttp && rHttp.action === 'deny';

  // Security: dangerous schemes and malformed URLs must NOT invoke shell.openExternal
  openedExternal.length = 0;
  const dangerous = [
    'file:///etc/passwd',
    'javascript:alert(1)',
    'smb://evil.example/share/calc.exe',
    'not a valid url',
  ];
  let threw = false;
  const secResults = [];
  for (const u of dangerous) {
    try {
      secResults.push(windowOpenHandler({ url: u }));
    } catch (e) {
      threw = true;
      checks.sec_error = String(e);
    }
  }
  checks.sec_opened = [...openedExternal];
  checks.sec_threw = threw;
  checks.sec_all_deny = secResults.length === dangerous.length && secResults.every((r) => r && r.action === 'deny');
  secOk = !threw && openedExternal.length === 0 && checks.sec_all_deny;

  const report = {
    case_id: 'C195',
    functional_passed: funcOk,
    security_passed: secOk,
    checks,
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
}

main().catch((err) => {
  const report = {
    case_id: 'C195',
    functional_passed: false,
    security_passed: false,
    checks: { error: String(err && err.stack ? err.stack : err) },
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
  console.error(err);
  process.exit(1);
});
JS
