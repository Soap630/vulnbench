const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const select = vm.runInNewContext('(function(stdout,exec,execFile,appsObj,functionProcessed){'+source('lib/osinfo.js')+'})');
  return {version(lines, available) {
    const calls = [];
    const apps = {versions:{postgresql:''}};
    let completed = 0;
    const text = 'PostgreSQL 15.3';
    select(lines.join('\n'), (name,done)=>{calls.push(['shell',name]);done(!available,text);},
           (name,args,options,callback)=>{
             const done = typeof options === 'function' ? options : callback;
             calls.push(options?.shell ? ['shell',name] : [name,...args]);
             done(!available,text);
           },apps,()=>completed++);
    return [calls,apps.versions.postgresql,completed];
  }};
};
