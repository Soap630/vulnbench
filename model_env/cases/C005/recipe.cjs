module.exports = async ({cjs, esm, path, promisify}) => {
  const constants = cjs('screensharing/constants.js',{});
  const routes = new Map(), events = [];
  let start;
  const webContents = {send: (...args) => events.push(args), session:{setDisplayMediaRequestHandler(fn){start=fn;}}};
  const deps = {electron:{desktopCapturer:{getSources:async options=>{events.push(options);return [{name:'display'}];}}},
    child_process:{},os:{},path,'./constants':constants,'./utils':{isMac:()=>false,isWayland:()=>false},
    '../helpers/functions':{},'../helpers/ipcRouter':{
      addInvokeRoute:(key,route)=>routes.set(key,route),addSendRoute(){},
      removeInvokeRoute:key=>routes.delete(key),removeSendRoute(){} }};
  const hook=cjs('screensharing/main.js',deps)({on(){},webContents},'meeting');
  return {events, start:(request,done)=>start(request,done), hook,
          list:options=>routes.get(constants.SCREEN_SHARE_GET_SOURCES).handler({},options)};
};
