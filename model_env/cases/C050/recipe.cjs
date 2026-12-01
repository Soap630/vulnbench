const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

module.exports = ({ root }) => {
  const file = path.join(root, 'store/cafs/src/parseTarball.ts');
  const body = fs.readFileSync(file, 'utf8');
  const indexFile = vm.runInNewContext(
    '(files, fileName, blockStart, mode, fileSize) => {\n' + body + '\n}',
    { path: { posix: path.posix } }, { filename: file }
  );
  return { indexFile };
};
