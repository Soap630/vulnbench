const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

module.exports = function load({ root = process.argv[2] } = {}) {
  const filename = path.join(root, 'lib/browser/guest-window-manager.js');
  const text = fs.readFileSync(filename, 'utf8');
  return { mergeOptions: vm.runInNewContext(text + '\n;mergeOptions', {}, { filename }) };
};
