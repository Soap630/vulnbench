const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

module.exports = function load({root = process.argv[2]} = {}) {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
  async function pack(context, binaries) {
    const calls = [];
    if (!manifest.build.afterPack) return calls;
    const hook = path.resolve(root, manifest.build.afterPack);
    if (!hook.startsWith(path.resolve(root) + path.sep)) throw Error('Hook outside component source');
    const options = ['RunAsNode', 'EnableNodeOptionsEnvironmentVariable',
      'EnableNodeCliInspectArguments', 'EnableCookieEncryption'];
    const dependencies = {
      path,
      fs: { existsSync: file => binaries.includes(file) },
      '@electron/fuses': {
        FuseVersion: { V1: 'v1' },
        FuseV1Options: Object.fromEntries(options.map(name => [name,name])),
        flipFuses: async (binary, flags) => { calls.push({binary, flags}); },
      },
    };
    const module = {exports: {}};
    vm.runInNewContext(fs.readFileSync(hook, 'utf8'), {
      module, exports: module.exports,
      require(name) {
        if (!Object.hasOwn(dependencies, name)) throw Error('Unknown fixture module ' + name);
        return dependencies[name];
      },
    }, {filename: hook});
    await (module.exports.default || module.exports)(context);
    return calls;
  }
  return {manifest, pack};
};
