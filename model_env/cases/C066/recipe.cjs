const fs = require('node:fs');

module.exports = ({root, cjs, path}) => {
  const build = JSON.parse(fs.readFileSync(path.join(root, 'electron-builder.json'), 'utf8'));
  const targets = [];
  const modes = ['RunAsNode', 'EnableNodeCliInspectArguments'];
  const hook = cjs(build.afterPack, {
    path,
    child_process: {spawnSync() { throw Error('Unexpected permission change'); }},
    '@electron/fuses': {
      FuseVersion: {V1: '1'},
      FuseV1Options: Object.fromEntries(modes.map(name => [name, name])),
      async flipFuses(binary, options) { targets.push({binary, options}); }
    }
  }).default;
  async function packageFor(platform, output) {
    targets.length = 0;
    await hook({electronPlatformName: platform, appOutDir: output,
      packager: {executableName: 'mattermost'}, targets: []});
    return targets.slice();
  }
  return {packageFor};
};
