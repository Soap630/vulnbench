const fs = require('node:fs');
const os = require('node:os');
const vm = require('node:vm');
const {execFileSync} = require('node:child_process');
const {stripTypeScriptTypes} = require('node:module');

module.exports = async ({root, path, esm}) => {
  const read = name => fs.readFileSync(path.join(root, name), 'utf8');
  const fragment = read('shell/browser/web_contents_preferences.cc');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'preferences-'));
  let rows;
  try {
    const native = `#include <iostream>
namespace options { enum Key { kNodeIntegration, kNodeIntegrationInWorker, kNodeIntegrationInSubFrames }; }
struct Dict { void Set(options::Key key, bool value) { std::cout << key << "=" << value << " "; } };
int main(){ for (bool node_integration_in_worker_ : {false, true}) {
  bool node_integration_ = true, node_integration_in_sub_frames_ = false; Dict dict;
  ${fragment}
  std::cout << "\\n"; } }`;
    fs.writeFileSync(path.join(dir,'prefs.cc'), native);
    execFileSync('g++', ['-std=c++20','prefs.cc','-o','prefs'], {cwd:dir});
    rows = execFileSync(path.join(dir,'prefs'), {encoding:'utf8'}).trim().split('\n');
  } finally { fs.rmSync(dir, {recursive:true, force:true}); }
  const keys = ['nodeIntegration', 'nodeIntegrationInWorker', 'nodeIntegrationInSubFrames'];
  const snapshots = rows.map(row => Object.fromEntries(row.trim().split(/\s+/).map(pair => {
    const [key, value] = pair.split('='); return [keys[Number(key)], value === '1'];
  })));
  const view = vm.runInNewContext(stripTypeScriptTypes(read('lib/browser/guest-view-manager.ts')) + '\nmakeWebPreferences',
                                  {parseWebViewWebPreferences: str => JSON.parse(str)});
  const window = await esm('lib/browser/guest-window-manager.ts');
  function options(index, requested, override) {
    const embedder = {zoomFactor:2, getLastWebPreferences: () => snapshots[index]};
    return {snapshot:snapshots[index], view:view(embedder, {webpreferences:JSON.stringify(requested)}),
            window:window.makeWebPreferences({embedder, insecureParsedWebPreferences:requested, secureOverrideWebPreferences:override})};
  }
  return {options};
};
