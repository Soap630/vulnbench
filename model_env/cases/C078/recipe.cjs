const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
module.exports = async ({root, path, esm}) => {
  const base = 'apps/client/src/';
  const read = name => fs.readFileSync(path.join(root, base, name), 'utf8');
  const utils = await esm(base + 'services/utils.ts');
  const autocomplete = new vm.Script(stripTypeScriptTypes(read('services/note_autocomplete.ts')) + '\nhtml');
  const quick = new vm.Script(stripTypeScriptTypes(read('widgets/quick_search.ts')) + '\nitemHtml');
  function render(icon, title, action) {
    const row = {icon, action, highlightedNotePathTitle: title};
    return [autocomplete.runInNewContext({suggestion:row, escapeHtml:utils.escapeHtml}),
            quick.runInNewContext({result:row, utils})];
  }
  return {render};
};
