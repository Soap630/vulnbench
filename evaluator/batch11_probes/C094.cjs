module.exports=({local})=>{
  for(const args of [['posix','/Notes','Annual/Plan'],['posix','/Notes','/Elsewhere'],['windows','C:\\Notes','Annual\\Plan'],['windows','C:\\Notes','D:\\Calendar']]) console.log(local(...args));
};
