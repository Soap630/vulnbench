const report = require('../probe_io/result.cjs');
module.exports=({request})=>{
 for(const channel of ['sync-func','async']){
   for(const [primary, method] of [[true,'notes'],[false,'notes'],[true,'unknownLabel']]){
     report(JSON.stringify(request(channel,primary,method,'Agenda')));
   }
 }
};
