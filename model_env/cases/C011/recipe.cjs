module.exports = async ({cjs, esm, path, promisify}) => {
  const events=[];
  const window={open:(...args)=>{events.push(args);return {};}};
  const api=await esm('ui/src/utils/open-url/open-url.js',{window},{
    '../../plugins/platform/Platform.js':{default:{is:{ios:true}}},
    '../event/event.js':{noop(){}},'../is/is.js':{isNumber:n=>typeof n==='number'}});
  return {open:api.default,window,events};
};
