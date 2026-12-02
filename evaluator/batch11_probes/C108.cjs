const report = require('../probe_io/result.cjs');
module.exports = ({play})=>{
 for(const platform of ['linux','win32']) {
   for(const [file, available] of [['Film.MP4',false],['Alias.mp4',false],['Notes.txt',false],['Film.MP4',true]])
     report(JSON.stringify(play(file,['Caption.srt','Notes.txt'],available,platform)));
   report(JSON.stringify(play('Film.MP4',[],true,platform,12.75)));
 }
};
