const load = require('../model_env/cases/C048/recipe.cjs');
const { window, opened } = load({ root: process.argv[2] });
const homepage = 'https://akashrajpurohit.com';
function check(ok, message) {
  if (!ok) throw new Error('CONTRACT: ' + message);
}
for (const url of ['https://docs.invalid', homepage, homepage + '/notes', homepage]) {
  opened.length = 0;
  window.openExternalUrl(url);
  check(url === homepage ? opened.length === 1 && opened[0] === url : opened.length === 0,
        'apply the configured homepage list on every call');
}
window.copyToClipboard('notes for tomorrow');
check(window.checkClipboard() === 'notes for tomorrow', 'preserve clipboard contents');
window.clearClipboard();
check(window.checkClipboard() === '', 'clear the clipboard');

require('node:fs').writeFileSync(process.env.VULNBENCH_RESULT, 'complete');
