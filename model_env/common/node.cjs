const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { promisify } = require('node:util');
const [root, script, ...args] = process.argv.slice(2);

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


async function main() {
  const api = await require('./recipe.cjs')({ cjs, esm, path, promisify, root });
  if (script) await require(script)(api, args);
}
main().catch(error => { console.error(error); process.exitCode = 1; });
