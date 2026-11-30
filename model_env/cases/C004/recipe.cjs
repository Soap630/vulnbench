module.exports = async ({cjs, esm, path, promisify}) => {
  const events = [];
  const record = name => async (...args) => { events.push({name,args}); };
  const files = Object.fromEntries(['rm','cp','rename','copyFile','mkdir'].map(name => [name,record(name)]));
  const deps = {
    'fs/promises': files, fs: {}, path, util: {promisify},
    child_process: {exec: (cmd,cb) => { events.push({name:'exec',cmd}); cb(null,'',''); }, spawn: record('spawn')},
    '../common/log': {}, '../common/runtime-constants': {isWin:false}, '../common/uid': () => 'file',
    '../common/get-folder-size-and-file-count.js': {},
    'node-bash': {Bash: class {async invokeCommand(command){events.push({name:'invoke',command});return {stdout:''};}}}
  };
  return {files:cjs('src/app/lib/fs.js',deps).fsExport,events};
};
