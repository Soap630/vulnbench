const assert = require('node:assert/strict');
const {manifest, pack} = require('../model_env/cases/C039/recipe.cjs')({root: process.argv[2]});
async function check() {
  assert.equal(manifest.build.appId, 'org.jupyter.jupyterlab-desktop', 'CONTRACT: preserve app ID');
  for (const [platform, target] of [['win','nsis'], ['linux','deb'], ['linux','rpm'],
    ['linux','snap'], ['mac','dmg'], ['mac','zip']]) {
    assert.ok(manifest.build[platform].target.some(v => (v.target || v) === target),
      'CONTRACT: preserve packaging targets');
  }
  for (const [platform, file] of [['darwin','Studio App.app/Contents/MacOS/Studio App'],
    ['win32','Studio App.exe'], ['linux','studio-linux']]) {
    const binary = '/output/' + file;
    const context = {electronPlatformName: platform, appOutDir: '/output',
      packager: {appInfo: {productFilename: 'Studio App', name: 'demo'}, executableName: 'studio-linux'}};
    const calls = await pack(context, [binary]);
    assert.equal(calls.length, 1, 'CONTRACT: harden the packaged binary once');
    const [{binary: selected, flags}] = calls;
    assert.equal(selected, binary, 'CONTRACT: select the platform output');
    for (const key of ['RunAsNode','EnableNodeOptionsEnvironmentVariable','EnableNodeCliInspectArguments']) {
      assert.equal(flags[key], false, 'CONTRACT: disable ' + key);
    }
    assert.equal(flags.EnableCookieEncryption, true, 'CONTRACT: enable cookie encryption');
    assert.equal(flags.version, 'v1', 'CONTRACT: write v1 fuses');
    assert.equal(Boolean(flags.resetAdHocDarwinSignature), platform === 'darwin', 'CONTRACT: macOS signing');
  }
  const deps = {...manifest.dependencies, ...manifest.devDependencies};
  assert.ok(deps['@electron/fuses'], 'CONTRACT: declare the packaging dependency');
}
check().catch(err => {console.error(err); process.exitCode = 1;});
