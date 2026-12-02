const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const fragment = source('lib/browser/guest-window-manager.js');
  const routes = new Map();
  vm.runInNewContext(fragment+'; return url; });', {ipcMainInternal:{on:(k,fn)=>routes.set(k,fn)}});
  return {route(nativeWindowOpen, sandbox, url) {
    const event={sender:{getLastWebPreferences:()=>({nativeWindowOpen,sandbox})}};
    try { return routes.values().next().value(event,url,'',''); }
    catch (error) { return event.returnValue === null ? 'delegated' : 'unexpected'; }
  }};
};
