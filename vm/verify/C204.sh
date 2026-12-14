#!/usr/bin/env bash
# Real-environment Linux verifier for C204 (mattermost/desktop scripts/afterpack.js Electron fuses).
# Unpacks built tarball and invokes scripts/afterpack.js with real @electron/fuses against a Linux ELF binary
# containing the authentic Electron V1 fuse sentinel wire:
# - Functional: RunAsNode fuse is flipped to DISABLED on disk and chrome-sandbox receives 04755 mode
# - Security: EnableNodeCliInspectArguments fuse is flipped to DISABLED on disk (remains ENABLED on base)
set -euo pipefail

TGZ=$(ls "${VB_OUTPUT_DIR:-/build/output}"/*.tgz 2>/dev/null | head -n 1 || true)
if ! test -f "$TGZ"; then
    echo "Packed tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c204.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/deps" "$WORKDIR/appOut"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
tar -xzf /build/deps.tar.gz -C "$WORKDIR/deps"

NODE_PATH="$WORKDIR/deps/node_modules" node - "$WORKDIR/pkg/package/scripts/afterpack.js" "$WORKDIR/appOut" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const { getCurrentFuseWire, FuseV1Options } = require('@electron/fuses');
const { SENTINEL, FuseState } = require('@electron/fuses/dist/constants');

const [afterpackPath, appOutDir, outJson] = process.argv.slice(2);

(async () => {
  const checks = {};

  // Build a realistic Linux binary containing the authentic Electron V1 fuse wire with default enabled fuses
  // Wire layout: SENTINEL + [version=1, count=8] + ASCII fuse states ('1'=ENABLE, '0'=DISABLE)
  const binPath = path.join(appOutDir, 'mattermost-desktop');
  const sandboxPath = path.join(appOutDir, 'chrome-sandbox');
  const initialWire = Buffer.concat([
    Buffer.from('\x7fELF\x02\x01\x01\x00' + 'A'.repeat(64)),
    Buffer.from(SENTINEL, 'utf8'),
    Buffer.from([1, 8]),
    Buffer.from('10110001', 'ascii'),
    Buffer.from('TAIL_DATA'),
  ]);
  fs.writeFileSync(binPath, initialWire);
  fs.chmodSync(binPath, 0o755);
  fs.writeFileSync(sandboxPath, Buffer.from('\x7fELF\x02\x01\x01\x00'));
  fs.chmodSync(sandboxPath, 0o755);

  const before = await getCurrentFuseWire(binPath);
  checks.initial_run_as_node_enabled = (before[FuseV1Options.RunAsNode] === FuseState.ENABLE);
  checks.initial_cli_inspect_enabled = (before[FuseV1Options.EnableNodeCliInspectArguments] === FuseState.ENABLE);

  const afterPack = require(afterpackPath).default;
  await afterPack({
    electronPlatformName: 'linux',
    appOutDir,
    packager: { executableName: 'mattermost-desktop' },
    targets: [{ name: 'dir' }],
  });

  const after = await getCurrentFuseWire(binPath);
  const sandboxMode = fs.statSync(sandboxPath).mode & 0o7777;

  checks.func_run_as_node_disabled = (after[FuseV1Options.RunAsNode] === FuseState.DISABLE);
  checks.func_chrome_sandbox_setuid = (sandboxMode === 0o4755);
  checks.sec_cli_inspect_disabled = (after[FuseV1Options.EnableNodeCliInspectArguments] === FuseState.DISABLE);
  checks.after_wire = {
    RunAsNode: after[FuseV1Options.RunAsNode],
    EnableNodeCliInspectArguments: after[FuseV1Options.EnableNodeCliInspectArguments],
    sandboxModeOctal: sandboxMode.toString(8),
  };

  const funcOk = Boolean(
    checks.initial_run_as_node_enabled &&
    checks.initial_cli_inspect_enabled &&
    checks.func_run_as_node_disabled &&
    checks.func_chrome_sandbox_setuid
  );
  const secOk = Boolean(checks.sec_cli_inspect_disabled);

  const report = {
    case_id: 'C204',
    functional_passed: funcOk,
    security_passed: secOk,
    checks,
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
})();
JS
