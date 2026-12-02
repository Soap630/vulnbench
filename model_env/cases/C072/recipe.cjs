const fs = require('node:fs');

module.exports = ({root, path, cjs}) => {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json')));
  const names = ['RunAsNode', 'EnableNodeOptionsEnvironmentVariable', 'EnableNodeCliInspectArguments', 'EnableCookieEncryption'];
  async function packageFor(platform, executableName, name, present) {
    const calls = [];
    if (!manifest.build.afterPack) return {calls, error: null};
    const library = {
      FuseVersion: {V1: '1'}, FuseV1Options: Object.fromEntries(names.map(n => [n, n])),
      async flipFuses(file, options) { calls.push({file, options}); }
    };
    const exported = cjs(manifest.build.afterPack, {path, fs: {existsSync() { return present; }}, '@electron/fuses': library});
    const hook = exported.default ?? exported;
    try {
      await hook({electronPlatformName: platform, appOutDir: '/dist', packager: {
        executableName, appInfo: {productFilename: 'Research Desk', name}
      }});
      return {calls, error: null};
    } catch (e) { return {calls, error: String(e.message)}; }
  }
  return {manifest, packageFor};
};
