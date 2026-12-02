module.exports=({request})=>{
 for(const channel of ['sync-func','async']){
   for(const [primary, method] of [[true,'notes'],[false,'notes'],[true,'unknownLabel']]){
     console.log(JSON.stringify(request(channel,primary,method,'Agenda')));
   }
 }
};
