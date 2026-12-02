const report = require('../probe_io/result.cjs');
module.exports = async ({manifest, packageFor}) => {
  report(JSON.stringify([manifest.devDependencies['@electron/fuses'], manifest.build.afterSign, manifest.build.afterAllArtifactBuild]));
  for (const platform of ['darwin', 'linux', 'win32']) {
    report(JSON.stringify(await packageFor(platform, 'Capture Notes', true)));
    report(JSON.stringify(await packageFor(platform, 'Capture Notes', false)));
  }
};
