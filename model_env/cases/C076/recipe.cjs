const fs = require('node:fs');
const vm = require('node:vm');

module.exports = ({root, path}) => {
  const file = path.join(root, 'lib/browser/guest-window-manager.js');
  const BrowserWindow = {fromWebContents: () => null};
  const merge = vm.runInNewContext(fs.readFileSync(file, 'utf8') + '\nmergeBrowserWindowOptions', {BrowserWindow});
  function windowOptions(parent, child) {
    return merge({id: 17, browserWindowOptions: parent, getLastWebPreferences: () => parent.webPreferences || {}}, child);
  }
  return {windowOptions};
};
