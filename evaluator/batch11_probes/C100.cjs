const report = require('../probe_io/result.cjs');
module.exports=({route})=>{for(const opt of [[false,false,''],[false,false,'Notes'],[true,false,'Notes'],[false,true,'Notes']]) report(route(...opt));};
