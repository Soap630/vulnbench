module.exports = ({play})=>{
 for(const platform of ['linux','win32']) {
   for(const [file, available] of [['Film.MP4',false],['Alias.mp4',false],['Notes.txt',false],['Film.MP4',true]])
     console.log(JSON.stringify(play(file,['Caption.srt','Notes.txt'],available,platform)));
 }
};
