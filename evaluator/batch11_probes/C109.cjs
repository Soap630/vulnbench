module.exports=({version})=>{
 for (const [lines, running] of [
   [['/Library/A/postgres','/Library/B/postgres'],true],
   [['/Library/A/postgres','Notes with spaces'],true],
   [['Notes with spaces'],true],
   [['/Library/A/postgres'],false]
 ]) console.log(JSON.stringify(version(lines,running)));
};
