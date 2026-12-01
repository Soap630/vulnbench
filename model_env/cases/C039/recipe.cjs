const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

module.exports = ({ root }) => {
  function read(name) {
    return fs.readFileSync(path.join(root, 'lib', name), 'utf8');
  }
  const helpers = {};
  for (const name of ['normalize-windows-path.js', 'strip-trailing-slashes.js']) {
    const module = { exports: {} };
    vm.runInNewContext(read(name), { module, process: { env: {}, platform: 'darwin' } }, { filename: name });
    helpers['./' + name] = module.exports;
  }
  const pruneCache = vm.runInNewContext(read('unpack.js') + '\n;pruneCache', {
    require(name) {
      if (!Object.hasOwn(helpers, name)) throw new Error('Unknown cache dependency: ' + name);
      return helpers[name];
    }
  }, { filename: 'unpack.js' });
  return { pruneCache };
};
