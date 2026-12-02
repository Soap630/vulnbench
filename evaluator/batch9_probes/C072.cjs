const report = require('../probe_io/result.cjs');
module.exports = async ({manifest, packageFor}) => {
  report(JSON.stringify(manifest.devDependencies['@electron/fuses'] || null));
  for (const [platform, exe, pkg] of [['darwin'], ['win32'], ['linux', 'desk-bin', 'desk-pkg'], ['linux', '', 'desk-pkg'], ['linux']]) {
    report(JSON.stringify(await packageFor(platform, exe, pkg, true)));
    report(JSON.stringify(await packageFor(platform, exe, pkg, false)));
  }
};
