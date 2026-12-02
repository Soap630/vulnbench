const fs = require('node:fs');

module.exports = async ({ esm, path, root }) => {
  const directory = 'apps/desktop';
  const manifest = JSON.parse(fs.readFileSync(path.join(root, directory, 'package.json'), 'utf8'));
  const fuseNames = ['RunAsNode', 'EnableCookieEncryption', 'EnableNodeOptionsEnvironmentVariable',
    'EnableNodeCliInspectArguments', 'EnableEmbeddedAsarIntegrityValidation', 'OnlyLoadAppFromAsar',
    'LoadBrowserProcessSpecificV8Snapshot', 'GrantFileProtocolExtraPrivileges'];
  const types = {
    FuseVersion: { V1: '1' },
    FuseV1Options: Object.fromEntries(fuseNames.map((name, index) => [name, index]))
  };
  class FusesPlugin {
    constructor(config) { this.name = '@electron-forge/plugin-fuses'; this.config = config; }
  }
  const config = await esm(directory + '/electron-forge/forge.config.ts', {}, {
    '@electron/fuses': types, '@electron-forge/plugin-fuses': { FusesPlugin, default: FusesPlugin }
  });
  return { plugins: config.default.plugins, manifest };
};
