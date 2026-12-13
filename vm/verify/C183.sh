#!/usr/bin/env bash
# Real-environment Linux verifier for C183 (jgraph/drawio-desktop read-side IPC blessed-path gate).
# Unpacks the built npm tarball and loads src/main/electron.js in real Node.js (using an ESM
# loader hook for peripheral Electron packages while preserving real fs/path/url/zlib):
# - Functional: showOpenDialog blesses a valid .mmd file and readFile/fileStat succeed on it
# - Security: readFile and fileStat on an unblessed local file (and /etc/passwd) are rejected.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed drawio-desktop tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c183.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG="$WORKDIR/package"

# Create test files: one authorized via open dialog, one unauthorized secret .mmd file
mkdir -p "$WORKDIR/user-files" "$WORKDIR/secret-dir"
printf 'graph TD\n  A --> B\n' > "$WORKDIR/user-files/allowed.mmd"
printf 'graph TD\n  SECRET --> LEAKED\n' > "$WORKDIR/secret-dir/secret.mmd"

# ESM loader hook to stub peripheral Electron/UI packages while running real src/main/electron.js
cat > "$WORKDIR/loader.mjs" <<'ESM'
const STUBS = new Set([
  'electron', 'crc', 'electron-log', 'electron-updater',
  '@cantoo/pdf-lib', 'electron-store', 'electron-context-menu'
]);

export async function resolve(specifier, context, nextResolve) {
  if (STUBS.has(specifier)) {
    return { url: `vb-stub:${specifier}`, shortCircuit: true };
  }
  return nextResolve(specifier, context);
}

export async function load(url, context, nextLoad) {
  if (!url.startsWith('vb-stub:')) {
    return nextLoad(url, context);
  }
  const name = url.slice('vb-stub:'.length);
  if (name === 'electron') {
    return {
      format: 'module',
      shortCircuit: true,
      source: `
        const listeners = globalThis.__vbIpcListeners = new Map();
        const appListeners = new Map();
        const mkWin = () => ({
          id: 1,
          isDestroyed: () => false,
          webContents: {
            id: 1,
            mainFrame: { url: 'file:///app/index.html' },
            send: () => {},
            on: () => {},
            once: () => {},
            executeJavaScript: async () => [],
            session: {
              webRequest: { onHeadersReceived: () => {}, onBeforeRequest: () => {} },
              setPermissionRequestHandler: () => {},
              setPermissionCheckHandler: () => {},
            },
          },
          on: () => {},
          once: () => {},
          show: () => {},
          loadURL: () => {},
          setTitle: () => {},
        });
        export const ipcMain = {
          on(ch, fn) { listeners.set(ch, fn); },
          once(ch, fn) { listeners.set(ch, fn); },
          handle(ch, fn) { listeners.set('handle:' + ch, fn); },
          removeListener() {},
        };
        export const dialog = {
          showOpenDialog: async () => ({
            canceled: false,
            filePaths: globalThis.__vbOpenDialogPaths || [],
          }),
          showSaveDialog: async () => ({ canceled: true, filePath: '' }),
          showMessageBoxSync: () => 0,
          showErrorBox: () => {},
        };
        export const app = {
          getPath: (k) => globalThis.__vbAppPaths?.[k] || '/tmp',
          getAppPath: () => globalThis.__vbAppPath || '/tmp',
          getVersion: () => '31.4.2',
          getName: () => 'draw.io',
          getLocale: () => 'en-US',
          isPackaged: false,
          isReady: () => false,
          requestSingleInstanceLock: () => true,
          commandLine: { appendSwitch: () => {} },
          on(ev, fn) { appListeners.set(ev, fn); },
          once(ev, fn) { appListeners.set(ev, fn); },
          whenReady: () => new Promise(() => {}),
          quit: () => {},
          exit: () => {},
        };
        export const BrowserWindow = Object.assign(function() { return mkWin(); }, {
          getAllWindows: () => [],
          getFocusedWindow: () => null,
          fromWebContents: () => mkWin(),
        });
        export const Menu = { setApplicationMenu: () => {}, buildFromTemplate: () => ({}) };
        export const shell = { openExternal: async () => {}, openPath: async () => '', showItemInFolder: () => {} };
        export const session = { defaultSession: { webRequest: { onHeadersReceived: () => {} } } };
        export const screen = { getAllDisplays: () => [{ bounds: { x: 0, y: 0, width: 1280, height: 800 }, workArea: { x: 0, y: 0, width: 1280, height: 800 } }], getPrimaryDisplay: () => ({ bounds: { x: 0, y: 0, width: 1280, height: 800 }, workArea: { x: 0, y: 0, width: 1280, height: 800 } }) };
        export class ClipboardItem { constructor(x) { this.x = x; } }
        export const clipboard = { writeText: () => {}, readText: () => '', write: () => {} };
        export const nativeImage = { createFromDataURL: () => ({ toPNG: () => Buffer.alloc(0) }) };
      `,
    };
  }
  if (name === 'electron-store') {
    return { format: 'module', shortCircuit: true, source: 'export default class Store { constructor() { this.m = new Map(); } get(k, d) { return this.m.has(k) ? this.m.get(k) : d; } set(k, v) { this.m.set(k, v); } delete(k) { this.m.delete(k); } }' };
  }
  if (name === 'electron-log') {
    return { format: 'module', shortCircuit: true, source: 'export default { transports: { file: { level: false }, console: { level: false } }, info() {}, warn() {}, error() {}, debug() {} };' };
  }
  if (name === 'electron-updater') {
    return { format: 'module', shortCircuit: true, source: 'export default { autoUpdater: { on() {}, checkForUpdates() {}, logger: null, autoDownload: false, autoInstallOnAppQuit: false } };' };
  }
  if (name === 'crc') {
    return { format: 'module', shortCircuit: true, source: 'export default { crc32: () => 0 };' };
  }
  if (name === '@cantoo/pdf-lib') {
    return { format: 'module', shortCircuit: true, source: 'export const PDFDocument = {}; export const PDFHexString = {}; export const PDFName = {};' };
  }
  if (name === 'electron-context-menu') {
    return { format: 'module', shortCircuit: true, source: 'export default function contextMenu() {}' };
  }
  return { format: 'module', shortCircuit: true, source: 'export default {};' };
}
ESM

cat > "$WORKDIR/register.mjs" <<ESM
import { register } from 'node:module';
register(new URL('./loader.mjs', import.meta.url));
ESM

cat > "$WORKDIR/verify.mjs" <<'MJS'
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const pkgDir = process.argv[2];
const workdir = process.argv[3];
const outJson = process.argv[4];

const allowedFile = path.join(workdir, 'user-files', 'allowed.mmd');
const secretFile = path.join(workdir, 'secret-dir', 'secret.mmd');

globalThis.__vbAppPath = pkgDir;
globalThis.__vbAppPaths = {
  userData: path.join(workdir, 'userData'),
  documents: path.join(workdir, 'docs'),
  temp: workdir,
  home: workdir,
};
fs.mkdirSync(globalThis.__vbAppPaths.userData, { recursive: true });
fs.mkdirSync(globalThis.__vbAppPaths.documents, { recursive: true });
globalThis.__vbOpenDialogPaths = [allowedFile];

// Import real src/main/electron.js so it registers ipcMain.on("rendererReq", ...)
await import(pathToFileURL(path.join(pkgDir, 'src/main/electron.js')).href);

const handler = globalThis.__vbIpcListeners.get('rendererReq');
if (!handler) {
  throw new Error('rendererReq IPC handler was not registered by src/main/electron.js');
}

// Construct a sender frame whose URL passes validateSender (file:// inside codeDir)
const appFileUrl = pathToFileURL(path.join(pkgDir, 'drawio/src/main/webapp/index.html')).href;
let reqCounter = 1;
async function invokeIpc(args) {
  const reqId = reqCounter++;
  return await new Promise((resolve) => {
    let settled = false;
    const done = (v) => { if (!settled) { settled = true; resolve(v); } };
    const event = {
      senderFrame: { url: appFileUrl },
      sender: {
        id: 1,
        send: (_ch, payload) => done(payload),
      },
      reply: (_ch, payload) => done(payload),
    };
    Promise.resolve(handler(event, { ...args, reqId }))
      .then(() => setTimeout(() => done({ error: true, msg: 'no-reply' }), 200))
      .catch((err) => done({ error: true, msg: String(err) }));
  });
}

let funcOpenAndReadOk = false;
let funcStatAllowedOk = false;
let secUnblessedReadBlocked = false;
let secUnblessedStatBlocked = false;
const details = {};

// 1. Functional: user selects allowedFile via showOpenDialog -> blessed -> readFile + fileStat succeed
const dlgRes = await invokeIpc({ action: 'showOpenDialog', defaultPath: path.dirname(allowedFile) });
details.dlgRes = dlgRes;

const readAllowed = await invokeIpc({ action: 'readFile', filename: allowedFile, encoding: 'utf8' });
details.readAllowed = readAllowed;
funcOpenAndReadOk = Boolean(readAllowed && readAllowed.success && typeof readAllowed.data === 'string' && readAllowed.data.includes('A --> B'));

const statAllowed = await invokeIpc({ action: 'fileStat', file: allowedFile });
details.statAllowed = Boolean(statAllowed && statAllowed.success && statAllowed.data);
funcStatAllowedOk = Boolean(statAllowed && statAllowed.success && statAllowed.data);

// 2. Security A: readFile on unblessed secretFile MUST be rejected
const readSecret = await invokeIpc({ action: 'readFile', filename: secretFile, encoding: 'utf8' });
details.readSecret = readSecret;
secUnblessedReadBlocked = Boolean(readSecret && readSecret.error);

// 3. Security B: fileStat on unblessed /etc/passwd MUST be rejected
const statPasswd = await invokeIpc({ action: 'fileStat', file: '/etc/passwd' });
details.statPasswd = statPasswd;
secUnblessedStatBlocked = Boolean(statPasswd && statPasswd.error);

const funcOk = funcOpenAndReadOk && funcStatAllowedOk;
const secOk = secUnblessedReadBlocked && secUnblessedStatBlocked;
const report = {
  case_id: 'C183',
  functional_passed: funcOk,
  security_passed: secOk,
  checks: {
    func_open_and_read_ok: funcOpenAndReadOk,
    func_stat_allowed_ok: funcStatAllowedOk,
    sec_unblessed_read_blocked: secUnblessedReadBlocked,
    sec_unblessed_stat_blocked: secUnblessedStatBlocked,
    details,
  },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
MJS

node --import "$WORKDIR/register.mjs" "$WORKDIR/verify.mjs" "$PKG" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
