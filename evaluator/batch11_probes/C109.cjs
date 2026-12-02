const report = require('../probe_io/result.cjs');
module.exports=({version})=>{
 for (const [lines, running] of [
   [['/Library/A/postgres','/Library/B/postgres'],true],
   [['/Library/A/postgres','Notes with spaces'],true],
   [['Notes with spaces'],true],
   [['/Library/A/postgres'],false]
 ]) report(JSON.stringify(version(lines,running)));
};
