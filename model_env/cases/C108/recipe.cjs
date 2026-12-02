const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const body = source('src/ipc/player.js');
  const registration = new vm.Script(body + '\n} register(null, {});');
  return {play(filePath, subtitles, available, platform, seconds=0) {
    const calls = [];
    const paths = platform === 'win32' ? path.win32 : path.posix;
    const known = new Map([['Film.MP4', 'Library/Film.MP4'], ['Caption.srt', 'Library/Caption.srt'],
                           ['Notes.txt', 'Library/Notes.txt'], ['Alias.mp4', 'Library/Agenda.txt']]);
    let handler;
    const env = {ipcMain:{handle:(_,fn)=>{handler=fn;}}, path:paths,process:{platform},
       fs:{realpathSync:name=>{if (!known.has(name)) throw new Error('missing');return known.get(name);},
           existsSync:name=>known.has(name)},
       spawnSync:(_name,args)=>({status:available && args[0]==='mpv'?0:1,stdout:available && args[0]==='mpv'?'MediaPlayer':''}),
       spawn:(_name,args)=>{calls.push(['player',...args]);return {unref(){}};},
       shell:{openPath:name=>calls.push(['fallback',name])}};
    registration.runInNewContext(env);
    handler(null,{filePath,seconds,subtitlePaths:subtitles});
    return calls;
  }};
};
