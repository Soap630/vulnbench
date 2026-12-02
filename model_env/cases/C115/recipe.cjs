const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const methods = new Map();
  const primary = {};
  const selected = [];
  const memoryService = {notes(label){selected.push(label); return label.toUpperCase()}};
  vm.runInNewContext(source('src/app/lib/ipc.js'),{
    globalState:{get:()=>({webContents:primary})},
    ipcMain:{on:(key,handler)=>methods.set(key,handler),handle:(key,handler)=>methods.set(key,handler)},
    ipcSyncFuncs:memoryService,asyncGlobals:memoryService,console:{error(){}, warn(){}, log(){}, info(){}, debug(){}}
  });
  return {request(channel, isPrimary, name, value) {
    selected.length=0;
    const event={sender:isPrimary?primary:{}};
    try {
      const answer=methods.get(channel)(event,{name,args:[value]});
      return [answer??event.returnValue??null,[...selected]];
    } catch { return ['handler-error',[...selected]]; }
  }};
};
