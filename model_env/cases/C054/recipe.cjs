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
  const config = await esm(directory + '/electron-forge/forge.config.ts', {}, { '@electron/fuses': types });
  return { plugins: config.default.plugins, manifest };
};
