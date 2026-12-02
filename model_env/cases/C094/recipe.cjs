const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const {stripTypeScriptTypes} = require('node:module');
  const ts = source('tabby-electron/src/services/platform.service.ts').replace(/^\s*import\s+\*\s+as\s+path\s+from\s+['"](?:node:)?path['"];?\s*$/m, '').replace('export function','function');
  const call = stripTypeScriptTypes(source('tabby-electron/src/sftpContextMenu.ts'), {mode:'transform'});
  const factory = vm.runInNewContext('(function(path){'+stripTypeScriptTypes(ts,{mode:'transform'})+'; return function(tempDir,item){'+call+';return tempPath};})');
  return {local(platform, base, name) {
    const labels=platform==='windows'?path.win32:path.posix;
    try { return factory(labels)(base,{name}); } catch { return 'refused'; }
  }};
};
