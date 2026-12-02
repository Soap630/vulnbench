const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const {stripTypeScriptTypes} = require('node:module');
  const rootDir = 'electron/';
  const body = source(rootDir+'preload.ts');
  const config = source(rootDir+'shared-with-frontend/ipc-events.const.ts');
  const main = source(rootDir+'ipc-handler.ts');
  const calls = [];
  const bridge = vm.runInNewContext(stripTypeScriptTypes('var api = {'+body+'}; api;'),{_send:(name,data)=>calls.push([name,data])});
  const exposed = vm.runInNewContext(stripTypeScriptTypes('enum Channels {'+config+'}; Object.values(Channels)',{mode:'transform'}));
  const setup = [];
  const host = {};
  for (const key of ['initGlobalShortcutsIpc','initExecIpc','initClipboardImageHandlers']) host[key]=()=>setup.push(key);
  vm.runInNewContext(main,host);
  return {inspect(tasks) {
    calls.length=0; bridge.updateTodayTasks(tasks);
    return [Object.keys(bridge).sort(),Array.from(exposed),setup,calls];
  }};
};
