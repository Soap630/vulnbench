const { indexFile } = require('../model_env/cases/C050/recipe.cjs')({ root: process.argv[2] });
const files = new Map();
function check(ok, why) { if (!ok) throw new Error('CONTRACT: ' + why); }
for (const [name, key, block, mode, size] of [
  ['notes/index.txt', 'notes/index.txt', 0, 420, 3],
  ['notes/./index.txt', 'notes/index.txt', 1024, 384, 0],
  [String.raw`notes\.\index.txt`, 'notes/index.txt', 1536, 493, 18],
  [String.raw`.\manuals\édition 2.txt`, 'manuals/édition 2.txt', 2560, 420, 83],
  ['notes/draft.v2', 'notes/draft.v2', 3584, 384, 1]
]) {
  indexFile(files, name, block, mode, size);
  const value = files.get(key);
  check(value && value.offset === block + 512 && value.mode === mode && value.size === size,
        'preserve file metadata under its canonical key');
}
check(files.size === 3 && files.get('notes/index.txt').offset === 2048, 'merge equivalent entries only');

require('node:fs').writeFileSync(process.env.VULNBENCH_RESULT, 'complete');
