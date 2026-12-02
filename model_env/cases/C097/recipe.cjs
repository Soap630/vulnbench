const fs = require('node:fs');
const vm = require('node:vm');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const code = source('src/util/import.ts');
  const prepare = vm.runInNewContext('(function(html, document, DOMParser){'+code+';return nodes;})');
  return {importStory(html) {
    const calls = [];
    const document = {createElement: name => ({kind:name, set innerHTML(value){ calls.push(['attached', value]); }}),
      createRange: () => ({createContextualFragment: value => ({value})})};
    class Parser { parseFromString(value, type) { calls.push([type,value]); return {body:{kind:'body'}}; } }
    const result = prepare(html, document, Parser);
    return [result.kind, calls];
  }};
};
