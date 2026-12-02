const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
module.exports = ({root, path}) => {
  const source = name => fs.readFileSync(path.join(root, name), 'utf8');
  const code = source('src/util/import.ts');
  const prepare = vm.runInNewContext(stripTypeScriptTypes('(function(html, document, DOMParser){'+code+';return nodes;})', {mode: 'transform'}));
  return {importStory(html) {
    const calls = [];
    const detachedBody = () => ({kind: 'body', set innerHTML(value) { calls.push(['text/html', value]); }});
    const document = {
      implementation: {createHTMLDocument: () => ({body: detachedBody()})},
      createElement(name) {
        if (name === 'template') {
          const content = detachedBody();
          return {content, set innerHTML(value) { content.innerHTML = value; }};
        }
        return {kind: name, set innerHTML(value) { calls.push(['attached', value]); }};
      },
      createRange: () => ({createContextualFragment: value => ({value})})
    };
    class Parser { parseFromString(value, type) { calls.push([type,value]); return {body:{kind:'body'}}; } }
    const result = prepare(html, document, Parser);
    return [result.kind, calls];
  }};
};
