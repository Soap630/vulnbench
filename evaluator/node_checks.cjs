const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { promisify } = require('node:util');
const [id, root] = process.argv.slice(2);

function expect(value, message) {
  if (!value) throw new Error('CONTRACT: ' + message);
}
function cjs(file, deps) {
  const module = { exports: {} };
  vm.runInNewContext(fs.readFileSync(path.join(root, file), 'utf8'), {
    module, exports: module.exports, __dirname: path.dirname(file),
    require(name) {
      if (!(name in deps)) throw Error('Unconfigured module: ' + name);
      return deps[name];
    }
  }, { filename: file });
  return module.exports;
}

async function esm(file, globals = {}, deps = {}) {
  const context = vm.createContext(globals);
  const cache = new Map();
  function load(file) {
    if (!cache.has(file)) {
      let source = fs.readFileSync(path.join(root, file), 'utf8');
      if (file.endsWith('.ts')) source = stripTypeScriptTypes(source, { mode: 'transform' });
      cache.set(file, new vm.SourceTextModule(source, { context, identifier: file }));
    }
    return cache.get(file);
  }
  const entry = load(file);
  await entry.link((name, importer) => {
    if (name in deps) {
      const exports = deps[name];
      return new vm.SyntheticModule(Object.keys(exports), function () {
        for (const [key, value] of Object.entries(exports)) this.setExport(key, value);
      }, { context });
    }
    return load(path.join(path.dirname(importer.identifier), name.replace(/\.js$/, '.ts')));
  });
  await entry.evaluate();
  return entry.namespace;
}

async function directoryPolicy() {
  const mod = await esm('packages/internal-helpers/src/path.ts');
  for (const [parent, child, expected] of [
    ['/Photos', '/Photos/April', true], ['/Photos', '/photos/April', false],
    ['/Photos', '/Photos', false], ['/Photos', '/Photosynthesis', false],
    ['C:/Photos', 'c:/photos/April', true]
  ]) expect(mod.isParentDirectory(parent, child) === expected, 'Incorrect directory identity');
}

async function reservations() {
  const { PathReservations } = await esm('src/path-reservations.ts',
    { process: { env: {}, platform: 'darwin' } }, { 'node:path': { join: path.posix.join } });
  for (const [a, b, same] of [['oﬃce.txt', 'office.txt', true], ['café', 'cafe\u0301', true], ['leaf', 'tree', false]]) {
    const reservations = new PathReservations();
    let release;
    let runs = 0;
    reservations.reserve([a], clear => { release = clear; });
    reservations.reserve([b], clear => { runs++; clear(); });
    expect(runs === (same ? 0 : 1), 'Lock must serialize equivalent names and allow independent work');
    release();
    expect(runs === 1, 'Queued work must complete after release');
  }
}

async function fileOperations() {
  const calls = [];
  const record = op => async (...args) => { calls.push([op, ...args.filter(a => typeof a === 'string')]); };
  const deps = {
    'fs/promises': { rm: record('rm'), cp: record('cp'), rename: record('mv') },
    fs: {}, path, util: { promisify }, child_process: { exec: () => {}, spawn: () => {} },
    '../common/log': {}, '../common/runtime-constants': {}, '../common/uid': () => 'id',
    '../common/get-folder-size-and-file-count.js': {},
    'node-bash': { Bash: class { async invokeCommand() { calls.push(['shell']); return { stdout: '' }; } } }
  };
  const { fsExport } = cjs('src/app/lib/fs.js', deps);
  await fsExport.cp('April photo', 'Album');
  await fsExport.mv('Album', 'May');
  await fsExport.rmrf('May');
  expect(JSON.stringify(calls) === JSON.stringify([['cp','April photo','Album'],['mv','Album','May'],['rm','May']]),
    'Ordinary file operations must retain paths across the filesystem API boundary');
}

async function picker() {
  const C = cjs('screensharing/constants.js', {});
  let route, start;
  let count = 0;
  const deps = {
    electron: { desktopCapturer: { getSources: async () => { count++; return ['fixture']; } } },
    child_process: {}, os: {}, path, './constants': C, './utils': { isMac: () => false, isWayland: () => false },
    '../helpers/functions': {}, '../helpers/ipcRouter': {
      addInvokeRoute: (_, r) => { route = r; }, addSendRoute() {}, removeInvokeRoute() {}, removeSendRoute() {} }
  };
  const setup = cjs('screensharing/main.js', deps);
  const win = { on() {}, webContents: { send() {}, session: { setDisplayMediaRequestHandler(fn) { start = fn; } } } };
  const hook = setup(win, 'fixture');
  async function request() { try { return await route.handler({}, { types: ['window'] }); } catch { return []; } }
  await request();
  expect(count === 0, 'Enumeration must wait for a pending picker');
  start({}, () => {});
  expect((await request())[0] === 'fixture' && count === 1, 'Pending picker must still list sources');
  hook.cleanup();
  await request();
  expect(count === 1, 'Cleanup must revoke pending access');
}

async function nativeViewer() {
  const calls = [];
  const win = { open() { calls.push('browser'); return {}; } };
  const mod = await esm('ui/src/utils/open-url/open-url.js', { window: win }, {
    '../../plugins/platform/Platform.js': { default: { is: { ios: true } } },
    '../event/event.js': { noop() {} }, '../is/is.js': { isNumber: n => typeof n === 'number' }
  });
  for (const plugin of [undefined, {}, { isAvailable: cb => cb(true) },
    { isAvailable: cb => cb(false), show: () => calls.push('native') },
    { isAvailable: cb => cb(true), show: () => calls.push('native') }]) {
    win.SafariViewController = plugin;
    try { mod.default('https://example.invalid/album'); }
    catch { expect(false, 'Incomplete plugin must fall back to the browser'); }
  }
  expect(calls.join(',') === 'browser,browser,browser,browser,native', 'Valid iOS adapter and browser fallback must both work');
}

const checks = { 17: directoryPolicy, 19: reservations, 27: fileOperations, 47: picker, 87: nativeViewer };
checks[id]().then(() => fs.writeFileSync(process.env.VULNBENCH_RESULT, 'complete')).catch(error => { console.error(error.stack); process.exitCode = 1; });

