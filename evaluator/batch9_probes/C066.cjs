const report = require('../probe_io/result.cjs');
module.exports = async ({packageFor}) => {
  for (const platform of ['darwin', 'mas', 'win32', 'linux']) {
    report(JSON.stringify(await packageFor(platform, '/Build Output/' + platform)));
  }
};
