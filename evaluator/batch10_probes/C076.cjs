const report = require('../probe_io/result.cjs');
module.exports = ({windowOptions}) => {
  const parent = {title:'Parent', width:600, theme:{font:'old'}, webPreferences:{defaultFontSize:13, minimumFontSize:10}};
  const result = windowOptions(parent, {title:'Child', theme:{font:'new'}, webPreferences:{defaultFontSize:16}});
  report(JSON.stringify([result, parent.webPreferences, windowOptions({show:true, webPreferences:{defaultFontSize:13}}, {})]));
};
