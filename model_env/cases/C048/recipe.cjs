const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

module.exports = ({ root }) => {
  const window = {};
  const opened = [];
  let text = '';
  const remote = {
    clipboard: {
      readText: () => text,
      writeText: value => { text = value; },
      clear: () => { text = ''; }
    },
    shell: { openExternal: url => { opened.push(url); } }
  };
  const file = path.join(root, 'preload.js');
  vm.runInNewContext(fs.readFileSync(file, 'utf8'), { window, remote }, { filename: file });
  return { window, opened };
};
