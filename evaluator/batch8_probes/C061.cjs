const report = require('../probe_io/result.cjs');
module.exports = ({options}) => {
  const preferences = {defaultFontSize: 13};
  const prepared = {width: 1024, webPreferences: preferences};
  const results = [undefined, 0, 18, 37].map(flags => options(flags, prepared));
  report(JSON.stringify({results, preferences}));
};
