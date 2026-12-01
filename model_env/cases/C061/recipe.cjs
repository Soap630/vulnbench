module.exports = async ({root, path}) => {
  const vm = require('node:vm');
  const fs = require('node:fs');
  const {stripTypeScriptTypes} = require('node:module');
  const file = 'lib/browser/guest-window-manager.ts';
  const source = fs.readFileSync(path.join(root, file), 'utf8');
  const context = vm.createContext({parseFeatures: features => ({options:{title: features}})});
  const module = new vm.SourceTextModule(stripTypeScriptTypes(source), {context, identifier:file});
  await module.link(name => {throw Error('Unexpected import ' + name);});
  await module.evaluate();
  function options(flags, overrides) {
    let result;
    module.namespace.openGuestWindow({
      windowOpenArgs:{url:'about:blank', frameName:'notes', features:'Notes'},
      overrideBrowserWindowOptions: overrides, inheritedSandboxFlags:flags,
      createWindow: value => {result = value;}
    });
    return result;
  }
  return {options};
};
