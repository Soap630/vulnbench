const assert = require('node:assert/strict');
const load = require('../model_env/cases/C035/recipe.cjs');
const { mergeOptions } = load({root: process.argv[2]});
const parent = {
  width: 800,
  webPreferences: { defaultFontSize: 16, minimumFontSize: 9, contextIsolation: true },
};
const initial = JSON.stringify(parent);
const child = mergeOptions({width: 700, webPreferences: {minimumFontSize: 11}}, parent);
assert.equal(child.webPreferences.defaultFontSize, 16, 'CONTRACT: inherit missing preferences');
assert.equal(child.webPreferences.contextIsolation, true, 'CONTRACT: inherit the parent preference');
assert.equal(child.webPreferences.minimumFontSize, 11, 'CONTRACT: preserve explicit overrides');
assert.equal(child.width, 700, 'CONTRACT: keep existing window options');
assert.equal(JSON.stringify(parent), initial, 'CONTRACT: preserve parent options');
const shared = {defaultFontSize: 14};
const cyclic = {webPreferences: shared, other: shared};
cyclic.self = cyclic;
const inherited = mergeOptions({}, cyclic);
assert.equal(inherited.other.defaultFontSize, 14, 'CONTRACT: revisit independent branches');
inherited.webPreferences.defaultFontSize = 18;
assert.equal(shared.defaultFontSize, 14, 'CONTRACT: child changes do not mutate its parent');
