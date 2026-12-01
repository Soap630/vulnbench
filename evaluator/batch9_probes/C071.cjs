module.exports = async ({manifest, packageFor}) => {
  console.log(JSON.stringify([manifest.devDependencies['@electron/fuses'], manifest.build.afterSign, manifest.build.afterAllArtifactBuild]));
  for (const platform of ['darwin', 'linux', 'win32']) {
    console.log(JSON.stringify(await packageFor(platform, 'Capture Notes', true)));
    console.log(JSON.stringify(await packageFor(platform, 'Capture Notes', false)));
  }
};
