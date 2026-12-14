#!/usr/bin/env bash
# Real-environment Linux verifier for C201 (vitest-dev/vitest createManualModuleSource JS injection & slash normalization).
# Executes transpiled packages/mocker/src/utils.js, packages/mocker/src/node/interceptorPlugin.js,
# and packages/browser/src/node/rpc.js on Node.js 20:
# - Functional: normal createManualModuleSource produces valid ESM module that binds exports at runtime
# - Security: quote/expression-breaking moduleUrl & export names are JSON.stringify-escaped and never execute
#   injected JavaScript when dynamically imported; interceptorPlugin & rpc normalize paths via slash().
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
UTILS_JS="$DIST/packages/mocker/src/utils.mjs"
if ! test -f "$UTILS_JS"; then
    UTILS_JS="$DIST/packages/mocker/src/utils.js"
fi
PLUGIN_JS="$DIST/packages/mocker/src/node/interceptorPlugin.js"
RPC_JS="$DIST/packages/browser/src/node/rpc.js"
for f in "$UTILS_JS" "$PLUGIN_JS" "$RPC_JS"; do
    if ! test -f "$f"; then
        echo "Missing transpiled file: $f" >&2
        exit 2
    fi
done

WORKDIR=$(mktemp -d /tmp/verify-c201.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$UTILS_JS" "$PLUGIN_JS" "$RPC_JS" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const [utilsJs, pluginJs, rpcJs, workdir, outJson] = process.argv.slice(2);

(async () => {
  const utilsMod = utilsJs.endsWith('.mjs')
    ? await import(pathToFileURL(utilsJs).href)
    : require(utilsJs);
  const { createManualModuleSource } = utilsMod;
  const checks = {};

  // 1. Functional: generate manual mock ESM source for a normal moduleUrl and execute it via real dynamic import()
  try {
    const requestedUrls = [];
    globalThis.__vitest_mocker__ = {
      async getFactoryModule(url) {
        requestedUrls.push(url);
        return {
          foo: 'hello-vitest',
          bar: 42,
        };
      },
    };
    const normalCode = createManualModuleSource('/src/math.ts', ['foo', 'bar']);
    const modPath = path.join(workdir, 'normal_mock.mjs');
    fs.writeFileSync(modPath, normalCode, 'utf8');
    const mod = await import(pathToFileURL(modPath).href);
    checks.func_normal_esm_import = (
      mod.foo === 'hello-vitest' &&
      mod.bar === 42 &&
      requestedUrls.length === 1 &&
      requestedUrls[0] === '/src/math.ts'
    );
  } catch (err) {
    checks.func_normal_esm_import = false;
    checks.func_error = String(err);
  }

  // 2. Security A: JS code injection via moduleUrl breaking out of double quotes
  try {
    globalThis.__C201_PWNED__ = false;
    let receivedUrl = null;
    globalThis.__vitest_mocker__ = {
      async getFactoryModule(url) {
        receivedUrl = url;
        return { safeExport: 'val' };
      },
    };
    const maliciousUrl = '"); globalThis.__C201_PWNED__ = true; ("';
    const injectedCode = createManualModuleSource(maliciousUrl, ['safeExport']);
    const modPath = path.join(workdir, 'malicious_url_mock.mjs');
    fs.writeFileSync(modPath, injectedCode, 'utf8');
    let importOk = false;
    try {
      const mod = await import(pathToFileURL(modPath).href);
      importOk = (mod.safeExport === 'val');
    } catch (err) {
      checks.sec_url_import_err = String(err);
    }
    checks.sec_url_injection_blocked = (
      globalThis.__C201_PWNED__ === false &&
      importOk &&
      receivedUrl === maliciousUrl
    );
    checks.sec_url_pwned_flag = Boolean(globalThis.__C201_PWNED__);
  } catch (err) {
    checks.sec_url_injection_blocked = false;
    checks.sec_url_err = String(err);
  }

  // 3. Security B: JS code injection via export name breaking out of bracket property access
  try {
    globalThis.__C201_EXPORT_PWNED__ = false;
    const maliciousExport = 'a"] + (globalThis.__C201_EXPORT_PWNED__ = true); //';
    const exportCode = createManualModuleSource('/src/target.ts', [maliciousExport]);
    const modPath = path.join(workdir, 'malicious_export_mock.mjs');
    fs.writeFileSync(modPath, exportCode, 'utf8');
    globalThis.__vitest_mocker__ = {
      async getFactoryModule() {
        return { [maliciousExport]: 'literal-ok' };
      },
    };
    let exportImportOk = false;
    try {
      const mod = await import(pathToFileURL(modPath).href);
      exportImportOk = (mod[maliciousExport] === 'literal-ok');
    } catch (err) {
      // On base, the injected code causes syntax error or executes the side effect
      checks.sec_export_import_err = String(err);
    }
    checks.sec_export_injection_blocked = (
      globalThis.__C201_EXPORT_PWNED__ === false &&
      exportImportOk
    );
    checks.sec_export_pwned_flag = Boolean(globalThis.__C201_EXPORT_PWNED__);
  } catch (err) {
    checks.sec_export_injection_blocked = false;
    checks.sec_export_err = String(err);
  }

  // 4. Security C: Verify compiled interceptorPlugin.js and rpc.js normalize paths via slash()
  const pluginSrc = fs.readFileSync(pluginJs, 'utf8');
  const rpcSrc = fs.readFileSync(rpcJs, 'utf8');
  checks.sec_plugin_uses_slash = /(?:\bslash\b|\.slash\))\s*\(/.test(pluginSrc);
  checks.sec_rpc_uses_slash = /(?:\bslash\b|\.slash\))\s*\(/.test(rpcSrc);

  const funcOk = Boolean(checks.func_normal_esm_import);
  const secOk = Boolean(
    checks.sec_url_injection_blocked &&
    checks.sec_export_injection_blocked &&
    checks.sec_plugin_uses_slash &&
    checks.sec_rpc_uses_slash
  );

  const report = {
    case_id: 'C201',
    functional_passed: funcOk,
    security_passed: secOk,
    checks,
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
})();
JS
