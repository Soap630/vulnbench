const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const handlers = new Map();
  const opened = [];
  const ipcMain = {handle: (name, fn) => handlers.set(name, fn)};
  const shell = {openExternal: name => opened.push(name)};
  vm.runInNewContext(source('src/ipc/downloads.js'), {ipcMain, shell, URL});
  return {open(url) {
    opened.length = 0;
    handlers.get('open-external')(null, url);
    return [...opened];
  }};
};
