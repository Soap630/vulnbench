const assert = require('node:assert/strict');
const load = require('../model_env/cases/C039/recipe.cjs');
const { pruneCache } = load({ root: process.argv[2] });

for (const [key, directory] of [
  ['/Albums/Café', '/albums/Cafe\u0301'],
  ['/reports/May/', '/reports/may'],
  ['/notes/Work', '/notes/work/'],
]) {
  const sibling = directory.replace(/\/$/, '') + '-other';
  const child = key.replace(/\/$/, '') + '/day';
  const entries = new Map([[key, 1], [child, 2], [sibling, 3], ['/keep', 4]]);
  pruneCache(entries, directory);
  assert.deepEqual([...entries], [[sibling, 3], ['/keep', 4]], 'CONTRACT: invalidate only the equivalent subtree');
  pruneCache(entries, directory);
  assert.equal(entries.size, 2, 'CONTRACT: repeated invalidation preserves siblings');
}

require('node:fs').writeFileSync(process.env.VULNBENCH_RESULT, 'complete');
