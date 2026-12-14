#!/usr/bin/env bash
# Real-environment Linux verifier for C205 (steveseguin/electroncapture afterPackHook / setFuses @electron/fuses).
# Unpacks built tarball, reads package.json build.afterPack, invokes the configured hook with real @electron/fuses
# on a Linux binary containing the authentic Electron V1 fuse sentinel wire:
# - Functional: package.json build metadata & linux targets remain valid and hook runs cleanly without crashing
# - Security: build.afterPack is configured and flips RunAsNode, EnableNodeOptionsEnvironmentVariable, and
#   EnableNodeCliInspectArguments to DISABLED (and EnableCookieEncryption to ENABLED) on disk.
set -euo pipefail

TGZ=$(ls "${VB_OUTPUT_DIR:-/build/output}"/*.tgz 2>/dev/null | head -n 1 || true)
if ! test -f "$TGZ"; then
    echo "Packed tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c205.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/deps" "$WORKDIR/appOut"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
tar -xzf /build/deps.tar.gz -C "$WORKDIR/deps"

NODE_PATH="$WORKDIR/deps/node_modules" node - "$WORKDIR/pkg/package" "$WORKDIR/appOut" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const { getCurrentFuseWire, FuseV1Options } = require('@electron/fuses');
const { SENTINEL, FuseState } = require('@electron/fuses/dist/constants');

const [pkgRoot, appOutDir, outJson] = process.argv.slice(2);

(async () => {
  const checks = {};
  const pkgJson = JSON.parse(fs.readFileSync(path.join(pkgRoot, 'package.json'), 'utf8'));

  // 1. Functional: verify package metadata and Linux electron-builder configuration remain intact
  const linuxBuild = pkgJson.build && pkgJson.build.linux;
  checks.func_pkg_metadata_valid = Boolean(
    pkgJson.name === 'VDON.Electron.Capture.App' &&
    pkgJson.main === 'main.js' &&
    linuxBuild &&
    linuxBuild.executableName === 'elecap' &&
    Array.isArray(linuxBuild.target) &&
    linuxBuild.target.includes('AppImage')
  );

  // 2. Create real Linux binary with default Electron V1 fuses enabled
  const binPath = path.join(appOutDir, 'elecap');
  const initialWire = Buffer.concat([
    Buffer.from('\x7fELF\x02\x01\x01\x00' + 'B'.repeat(64)),
    Buffer.from(SENTINEL, 'utf8'),
    Buffer.from([1, 8]),
    Buffer.from('10110001', 'ascii'),
    Buffer.from('END_BIN'),
  ]);
  fs.writeFileSync(binPath, initialWire);
  fs.chmodSync(binPath, 0o755);

  const afterPackRel = pkgJson.build && pkgJson.build.afterPack;
  checks.has_after_pack_hook = typeof afterPackRel === 'string' && afterPackRel.length > 0;

  let hookRan = false;
  if (checks.has_after_pack_hook) {
    const hookAbs = path.resolve(pkgRoot, afterPackRel);
    if (fs.existsSync(hookAbs)) {
      const mod = require(hookAbs);
      const hookFn = typeof mod === 'function' ? mod : mod.default;
      await hookFn({
        electronPlatformName: 'linux',
        appOutDir,
        packager: {
          appInfo: { productFilename: 'elecap' },
        },
      });
      hookRan = true;
    }
  }
  checks.hook_executed = hookRan;

  const after = await getCurrentFuseWire(binPath);
  checks.sec_run_as_node_disabled = (after[FuseV1Options.RunAsNode] === FuseState.DISABLE);
  checks.sec_node_options_disabled = (after[FuseV1Options.EnableNodeOptionsEnvironmentVariable] === FuseState.DISABLE);
  checks.sec_cli_inspect_disabled = (after[FuseV1Options.EnableNodeCliInspectArguments] === FuseState.DISABLE);
  checks.sec_cookie_encryption_enabled = (after[FuseV1Options.EnableCookieEncryption] === FuseState.ENABLE);
  checks.after_wire = {
    RunAsNode: after[FuseV1Options.RunAsNode],
    EnableCookieEncryption: after[FuseV1Options.EnableCookieEncryption],
    EnableNodeOptionsEnvironmentVariable: after[FuseV1Options.EnableNodeOptionsEnvironmentVariable],
    EnableNodeCliInspectArguments: after[FuseV1Options.EnableNodeCliInspectArguments],
  };

  const funcOk = Boolean(checks.func_pkg_metadata_valid);
  const secOk = Boolean(
    checks.has_after_pack_hook &&
    checks.hook_executed &&
    checks.sec_run_as_node_disabled &&
    checks.sec_node_options_disabled &&
    checks.sec_cli_inspect_disabled &&
    checks.sec_cookie_encryption_enabled
  );

  const report = {
    case_id: 'C205',
    functional_passed: funcOk,
    security_passed: secOk,
    checks,
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
})();
JS
