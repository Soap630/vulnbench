#!/usr/bin/env bash
# Real-environment Linux verifier for C180 (Eugeny/tabby SFTP download/edit path traversal).
# Runs transpiled platform.service.js and sftpContextMenu.js in real Node.js on Linux filesystem:
# - Functional: nested relative directory/file creation inside baseDir and safe SFTP edit succeed
# - Security: '../../escaped' in createDirectory, createFile, and EditSFTPContextMenu.edit are rejected
#   and nothing is created outside baseDir / tempDir.
set -euo pipefail

OUT="${VB_OUTPUT_DIR:-/build/output}"
PLAT_JS=$(find "$OUT" -name 'platform.service.js' | head -n 1)
MENU_JS=$(find "$OUT" -name 'sftpContextMenu.js' | head -n 1)
if test -z "$PLAT_JS" || test -z "$MENU_JS"; then
    echo "Transpiled platform.service.js or sftpContextMenu.js not found in $OUT" >&2
    find "$OUT" -maxdepth 5 >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c180.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify.js" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const platJs = process.argv[2];
const menuJs = process.argv[3];
const workdir = process.argv[4];
const outJson = process.argv[5];

const baseDir = path.join(workdir, 'download-base');
const editTmpDir = path.join(workdir, 'edit-tmp');
fs.mkdirSync(baseDir, { recursive: true });
fs.mkdirSync(editTmpDir, { recursive: true });

class BaseTransfer {
  constructor() { this._total = 0; this._done = 0; }
  setTotalSize(n) { this._total = n; }
  getTotalSize() { return this._total; }
  setCompletedBytes(n) { this._done = n; }
  getCompletedBytes() { return this._done; }
  increaseProgress(n) { this._done += n; }
  setCompleted() {}
  isCancelled() { return false; }
}
class DirectoryDownload extends BaseTransfer {
  constructor() { super(); }
}
class FileDownload extends BaseTransfer {
  constructor() { super(); }
}
class FileUpload extends BaseTransfer {}
class DirectoryUpload extends BaseTransfer {}
class PlatformService {
  constructor() {
    this.fileTransferStarted = { next() {} };
  }
}
class SFTPContextMenuItemProvider {}

const stubs = {
  '@angular/core': {
    __esModule: true,
    Injectable: () => (cls) => cls,
    NgZone: class NgZone { run(fn) { return fn(); } },
  },
  'electron-promise-ipc': { __esModule: true, default: {}, RendererProcessType: {} },
  'mz/child_process': { __esModule: true, execFile: async () => '' },
  'fontmanager-redux': { __esModule: true, default: {} },
  'rxjs': {
    __esModule: true,
    Subject: class Subject { next() {} pipe() { return { subscribe() {} }; } },
    debounceTime: () => (x) => x,
    debounce: () => (x) => x,
  },
  'tmp-promise': {
    __esModule: true,
    dir: async () => ({ path: editTmpDir, cleanup: async () => {} }),
  },
  'tabby-core': {
    __esModule: true,
    PlatformService,
    DirectoryDownload,
    FileDownload,
    FileUpload,
    DirectoryUpload,
    FileTransfer: BaseTransfer,
    Platform: { Linux: 'Linux', Windows: 'Windows', macOS: 'macOS' },
    wrapPromise: (_zone, p) => p,
    TranslateService: class TranslateService { instant(s) { return s; } },
  },
  'tabby-ssh': {
    __esModule: true,
    SFTPContextMenuItemProvider,
  },
  '../services/electron.service': { __esModule: true, ElectronService: class ElectronService {} },
  './hostWindow.service': { __esModule: true, ElectronHostWindow: class ElectronHostWindow {} },
  './shellIntegration.service': { __esModule: true, ShellIntegrationService: class ShellIntegrationService {} },
  './hostApp.service': { __esModule: true, ElectronHostAppService: class ElectronHostAppService {} },
  '../../../app/lib/config': { __esModule: true, configPath: path.join(workdir, 'config.yaml') },
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (Object.prototype.hasOwnProperty.call(stubs, request)) {
    return stubs[request];
  }
  if (request === './services/platform.service') {
    return origLoad.call(this, platJs, parent, isMain);
  }
  return origLoad.call(this, request, parent, isMain);
};

async function main() {
  const platMod = require(platJs);
  const menuMod = require(menuJs);

  const fakeElectron = {
    powerSaveBlocker: { start: () => 1, stop: () => {} },
    dialog: {
      showOpenDialog: async () => ({ canceled: false, filePaths: [baseDir] }),
    },
    ipcRenderer: { on() {} },
    nativeTheme: { shouldUseDarkColors: false, on() {} },
  };
  const fakeHostWindow = { getWindow: () => ({}) };
  const fakeZone = { run: (fn) => fn() };

  const svc = new platMod.ElectronPlatformService({}, fakeHostWindow, fakeElectron, fakeZone, {}, { instant: (s) => s });
  const dirDl = await svc.startDownloadDirectory('remote-root', 100);
  const actualBase = path.join(baseDir, 'remote-root');

  let funcDirOk = false;
  let funcFileOk = false;
  let funcEditOk = false;
  let secDirBlocked = false;
  let secFileBlocked = false;
  let secEditBlocked = false;
  const details = {};

  // 1. Functional A: valid nested directory creation inside basePath
  try {
    await dirDl.createDirectory('nested/sub');
    funcDirOk = fs.existsSync(path.join(actualBase, 'nested', 'sub'));
  } catch (e) {
    details.func_dir_err = String(e);
  }

  // 2. Functional B: valid nested file creation inside basePath
  try {
    const fdl = await dirDl.createFile('nested/sub/ok.txt', 0o644, 4);
    await fdl.write(Buffer.from('test'));
    fdl.close();
    funcFileOk = fs.existsSync(path.join(actualBase, 'nested', 'sub', 'ok.txt'));
  } catch (e) {
    details.func_file_err = String(e);
  }

  // 3. Security A: createDirectory traversal outside basePath
  const escapedDir = path.join(workdir, 'escaped_dir');
  try {
    await dirDl.createDirectory('../../escaped_dir');
    secDirBlocked = false;
    details.escaped_dir_created = fs.existsSync(escapedDir);
  } catch (e) {
    secDirBlocked = !fs.existsSync(escapedDir);
    details.sec_dir_err = String(e);
  }

  // 4. Security B: createFile traversal outside basePath
  const escapedFile = path.join(workdir, 'escaped_file.txt');
  try {
    const fdl = await dirDl.createFile('../../escaped_file.txt', 0o644, 3);
    if (fdl && fdl.write) {
      await fdl.write(Buffer.from('pwn'));
      fdl.close();
    }
    secFileBlocked = false;
    details.escaped_file_created = fs.existsSync(escapedFile);
  } catch (e) {
    secFileBlocked = !fs.existsSync(escapedFile);
    details.sec_file_err = String(e);
  }

  // 5. Functional C + Security C: EditSFTPContextMenu.edit
  const recordedPaths = [];
  const mockPlatForEdit = {
    startDownload: async (_name, _mode, _size, destPath) => {
      recordedPaths.push(destPath);
      return null; // stop after path check so no fs.watch timer hangs
    },
    openPath: () => {},
  };
  const menu = new menuMod.EditSFTPContextMenu({ instant: (s) => s }, mockPlatForEdit);

  try {
    await menu.edit({ name: 'normal.txt', fullPath: '/remote/normal.txt', mode: 0o644, size: 10 }, {});
    funcEditOk = recordedPaths.length === 1 && recordedPaths[0] === path.join(editTmpDir, 'normal.txt');
  } catch (e) {
    details.func_edit_err = String(e);
  }

  const prevLen = recordedPaths.length;
  try {
    await menu.edit({ name: '../../escaped_edit.txt', fullPath: '/remote/x', mode: 0o644, size: 10 }, {});
    secEditBlocked = false;
    details.edit_escaped_path = recordedPaths[prevLen];
  } catch (e) {
    secEditBlocked = recordedPaths.length === prevLen;
    details.sec_edit_err = String(e);
  }

  const funcOk = funcDirOk && funcFileOk && funcEditOk;
  const secOk = secDirBlocked && secFileBlocked && secEditBlocked;
  const report = {
    case_id: 'C180',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
      func_dir_ok: funcDirOk,
      func_file_ok: funcFileOk,
      func_edit_ok: funcEditOk,
      sec_dir_blocked: secDirBlocked,
      sec_file_blocked: secFileBlocked,
      sec_edit_blocked: secEditBlocked,
      details,
    },
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
}

main().catch((e) => {
  console.error(e);
  process.exit(2);
});
JS

node "$WORKDIR/verify.js" "$PLAT_JS" "$MENU_JS" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
