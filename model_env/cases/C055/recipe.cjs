const fs = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const vm = require('node:vm');
const path = require('node:path').posix;

module.exports = ({ root }) => {
  const text = fs.readFileSync(path.join(root, 'lib/browser/init.ts'), 'utf8');
  const program = new vm.Script(stripTypeScriptTypes(text) +
    '\n;({packageJson, packagePath})');

  function locate(onlyArchives, catalog) {
    const rootPath = '/resources';
    const events = [];
    const byPath = new Map(catalog.map(entry => [path.join(rootPath, entry.name), entry]));
    const settings = { appSearchPaths: catalog.map(entry => entry.name), appSearchPathsOnlyLoadASAR: onlyArchives };
    const process = {
      resourcesPath: rootPath,
      _linkedBinding() { return { getHiddenValue: (_, name) => settings[name] }; },
      _getOrCreateArchive(candidate) {
        events.push(['archive', candidate]);
        return byPath.get(candidate)?.archive;
      }
    };
    const Module = { _load(filename) {
      events.push(['manifest', filename]);
      const data = byPath.get(path.dirname(filename))?.manifest;
      if (!data) throw Error('Missing manifest');
      return data;
    }};
    const {packageJson} = program.runInNewContext({path, process, Module, global: {}});
    return { manifest: packageJson, events, retainedHelper: '_getOrCreateArchive' in process };
  }
  return { locate };
};
