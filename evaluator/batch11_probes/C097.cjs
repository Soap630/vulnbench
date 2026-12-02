const report = require('../probe_io/result.cjs');
module.exports=({importStory})=>{for(const text of ['Agenda','茶会']) report(JSON.stringify(importStory(text)));};
