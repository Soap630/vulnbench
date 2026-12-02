const fs = require('node:fs');

module.exports = ({root, path, cjs}) => {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json')));
  const names = ['RunAsNode', 'EnableNodeOptionsEnvironmentVariable', 'EnableNodeCliInspectArguments',
    'EnableCookieEncryption', 'EnableEmbeddedAsarIntegrityValidation', 'OnlyLoadAppFromAsar',
    'LoadBrowserProcessSpecificV8Snapshot', 'GrantFileProtocolExtraPrivileges'];
  async function packageFor(platform, product, present) {
    const events = [];
    if (!manifest.build.afterPack) return events;
    const storage = {existsSync() { return present; }, readdirSync() { return []; }};
    const mock = {
      FuseVersion: {V1: '1'}, FuseV1Options: Object.fromEntries(names.map(n => [n, n])),
      async flipFuses(file, options) { events.push({file, options}); }
    };
    const deps = {fs: storage, path, '@electron/fuses': mock};
    if (fs.existsSync(path.join(root, 'setFuses.js'))) deps['./setFuses'] = cjs('setFuses.js', deps);
    const exported = cjs(manifest.build.afterPack, deps);
    const hook = exported.default ?? exported;
    await hook({appOutDir: '/pack', electronPlatformName: platform, packager: {appInfo: {productFilename: product}}});
    return events;
  }
  return {manifest, packageFor};
};
