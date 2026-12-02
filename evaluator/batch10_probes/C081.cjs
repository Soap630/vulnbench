const report = require('../probe_io/result.cjs');
module.exports = ({options}) => {
  const records = [[0,true,14,{}],[1,false,12,{}],[0,true,11,{nodeIntegrationInWorker:true}]].map(([index,value,size,overrides]) => {
    const {snapshot,view,window} = options(index, {nodeIntegrationInWorker:value,defaultFontSize:size}, overrides);
    return [snapshot.nodeIntegrationInWorker, view.nodeIntegrationInWorker, window.nodeIntegrationInWorker,
            view.defaultFontSize, window.defaultFontSize];
  });
  report(JSON.stringify(records));
};
