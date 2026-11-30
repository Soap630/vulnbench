const assert = require('node:assert/strict');
const {view, window: child} = require('../model_env/cases/C038/recipe.cjs')({root: process.argv[2]});
const host = {zoomFactor: 1.25, getLastWebPreferences: () => ({nodeIntegrationInWorker: false, sandbox: true})};
const guest = view(host, {partition: 'reader', allowpopups: true});
const popup = child({embedder: host, insecureParsedWebPreferences: {defaultFontSize: 14}});
for (const prefs of [guest, popup]) {
  assert.equal(prefs.nodeIntegrationInWorker, false, 'CONTRACT: preserve explicit worker preference');
  assert.equal(prefs.sandbox, true, 'CONTRACT: inherit existing settings');
}
assert.equal(guest.zoomFactor, 1.25, 'CONTRACT: preserve zoom');
assert.equal(guest.partition, 'reader', 'CONTRACT: preserve partition');
assert.equal(popup.defaultFontSize, 14, 'CONTRACT: preserve window preferences');
const defaults = {zoomFactor: 1, getLastWebPreferences: () => ({})};
for (const prefs of [view(defaults, {}), child({embedder: defaults})]) {
  assert.equal(prefs.nodeIntegrationInWorker, undefined, 'CONTRACT: preserve the unspecified state');
}
const override = child({embedder: host, insecureParsedWebPreferences: {defaultFontSize: 12},
  secureOverrideWebPreferences: {defaultFontSize: 19}});
assert.equal(override.defaultFontSize, 19, 'CONTRACT: preserve main-process overrides');
