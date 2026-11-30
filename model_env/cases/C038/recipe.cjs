const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { fileURLToPath } = require('node:url');

module.exports = function load({root = process.argv[2]} = {}) {
  const api = {};
  for (const kind of ['view', 'window']) {
    const filename = path.join(root, 'lib/browser/guest-' + kind + '-manager.ts');
    const source = fs.readFileSync(filename, 'utf8').replace(/^export /gm, '');
    const js = stripTypeScriptTypes(source, { mode: 'transform' });
    const dependencies = {
      netBinding: {fileURLToFilePath: fileURLToPath},
      parseWebViewWebPreferences() {
        throw new Error('The fixture accepts structured preferences only');
      },
    };
    api[kind] = vm.runInNewContext(js + '\n;makeWebPreferences', dependencies, {filename});
  }
  return api;
};
