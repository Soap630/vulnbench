const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');

module.exports = ({ root }) => {
  const file = path.join(root, 'store/cafs/src/parseTarball.ts');
  const body = fs.readFileSync(file, 'utf8');
  const indexFile = vm.runInNewContext(
    stripTypeScriptTypes('(files, fileName, blockStart, mode, fileSize) => {\n' + body + '\n}', {mode: 'transform'}),
    { path: { posix: path.posix } }, { filename: file }
  );
  return { indexFile };
};
