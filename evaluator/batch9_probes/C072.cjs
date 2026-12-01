module.exports = async ({manifest, packageFor}) => {
  console.log(JSON.stringify(manifest.devDependencies['@electron/fuses'] || null));
  for (const [platform, exe, pkg] of [['darwin'], ['win32'], ['linux', 'desk-bin', 'desk-pkg'], ['linux', '', 'desk-pkg'], ['linux']]) {
    console.log(JSON.stringify(await packageFor(platform, exe, pkg, true)));
    console.log(JSON.stringify(await packageFor(platform, exe, pkg, false)));
  }
};
