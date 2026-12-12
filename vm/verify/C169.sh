#!/usr/bin/env bash
# Real-environment Linux verifier for C169 (tianma-if/edgeever desktop security boundaries).
# Unpacks the freshly built npm tarball and executes real Node.js ESM imports against:
# - apps/desktop/src/main/resource-url.mjs (resource response header hardening)
# - apps/desktop/src/main/window-open-policy.mjs (credentialed URL & navigation policy)
# - apps/desktop/src/main/acp-path-store.mjs (real Linux POSIX permission & excludedRoot validation)
set -euo pipefail

TGZ=$(ls "${VB_OUTPUT_DIR:-/build/output}"/*.tgz 2>/dev/null | head -n 1 || true)
if [ -z "$TGZ" ] || ! test -f "$TGZ"; then
    echo "Packaged tarball not found under ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c169.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
tar -xzf "$TGZ" -C "$WORKDIR"

MAIN_DIR="$WORKDIR/package/src/main"
if ! test -f "$MAIN_DIR/resource-url.mjs"; then
    echo "src/main/resource-url.mjs not found in built @edgeever/desktop package" >&2
    exit 2
fi

node --input-type=module - "$MAIN_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const mainDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const resMod = await import(pathToFileURL(path.join(mainDir, 'resource-url.mjs')).href);
const winMod = await import(pathToFileURL(path.join(mainDir, 'window-open-policy.mjs')).href);

// 1. Functional checks (must pass on both base and fixed)
const funcSafeId = resMod.isSafeResourceId('abc-123.png') === true && resMod.isSafeResourceId('../etc/passwd') === false;
const pngResp = resMod.cachedResourceResponse(Buffer.from('PNGDATA'), 'image/png', null);
const funcInlinePng = pngResp.status === 200 && (pngResp.headers.get('content-type') || '').toLowerCase() === 'image/png';
const funcPrintAllowed = winMod.isAllowedPrintPreviewUrl(
    'https://app.edgeever.local/note-print.html',
    'https://app.edgeever.local/notes',
) === true;

const funcOk = Boolean(funcSafeId && funcInlinePng && funcPrintAllowed);

// 2. Security checks (must fail on base, pass on fixed)
// 2a. HTML & SVG cached resource responses must downgrade to application/octet-stream + attachment + nosniff + sandbox CSP
const htmlResp = resMod.cachedResourceResponse(Buffer.from('<script>alert(1)</script>'), 'text/html; charset=utf-8', null);
const htmlCt = (htmlResp.headers.get('content-type') || '').toLowerCase();
const htmlNosniff = (htmlResp.headers.get('x-content-type-options') || '').toLowerCase() === 'nosniff';
const htmlCsp = (htmlResp.headers.get('content-security-policy') || '').toLowerCase();
const htmlDisp = (htmlResp.headers.get('content-disposition') || '').toLowerCase();
const secHtmlHardened =
    htmlCt === 'application/octet-stream' &&
    htmlNosniff &&
    htmlCsp.includes('sandbox') &&
    htmlDisp.includes('attachment');

const svgResp = resMod.cachedResourceResponse(Buffer.from('<svg onload="alert(1)"/>'), 'image/svg+xml', null);
const secSvgHardened =
    (svgResp.headers.get('content-type') || '').toLowerCase() === 'application/octet-stream' &&
    (svgResp.headers.get('content-disposition') || '').toLowerCase().includes('attachment');

// 2b. Print preview URL with embedded credentials must be rejected, and isAllowedAppNavigation must enforce origin/credentials
const secCredPrintBlocked = winMod.isAllowedPrintPreviewUrl(
    'https://attacker:pw@app.edgeever.local/note-print.html',
    'https://app.edgeever.local/notes',
) === false;

let secNavPolicyOk = false;
if (typeof winMod.isAllowedAppNavigation === 'function') {
    const okSame = winMod.isAllowedAppNavigation('https://app.edgeever.local/page', 'https://app.edgeever.local/index') === true;
    const noCred = winMod.isAllowedAppNavigation('https://user:pass@app.edgeever.local/page', 'https://app.edgeever.local/index') === false;
    const noCross = winMod.isAllowedAppNavigation('https://evil.example/page', 'https://app.edgeever.local/index') === false;
    secNavPolicyOk = okSame && noCred && noCross;
}

// 2c. Real Linux POSIX permission & excludedRoot check via acp-path-store.mjs
let secAcpPathPolicyOk = false;
const acpPathFile = path.join(mainDir, 'acp-path-store.mjs');
if (fs.existsSync(acpPathFile)) {
    const acpMod = await import(pathToFileURL(acpPathFile).href);
    if (typeof acpMod.validateTrustedAcpPath === 'function') {
        // Ensure workDir itself is 0700 so ancestor directory check on real Linux passes for trusted file
        fs.chmodSync(workDir, 0o700);
        const safeDir = path.join(workDir, 'safe-bin');
        const excludedDir = path.join(workDir, 'client-data');
        fs.mkdirSync(safeDir, { mode: 0o700, recursive: true });
        fs.mkdirSync(excludedDir, { mode: 0o700, recursive: true });

        const goodBin = path.join(safeDir, 'agent');
        const worldWritableBin = path.join(safeDir, 'writable-agent');
        const insideDataBin = path.join(excludedDir, 'inside-agent');
        fs.writeFileSync(goodBin, '#!/bin/sh\n', { mode: 0o700 });
        fs.writeFileSync(worldWritableBin, '#!/bin/sh\n', { mode: 0o777 });
        fs.chmodSync(worldWritableBin, 0o777);
        fs.writeFileSync(insideDataBin, '#!/bin/sh\n', { mode: 0o700 });

        let rejectedWorldWritable = false;
        try {
            await acpMod.validateTrustedAcpPath(worldWritableBin, { excludedRoot: excludedDir });
        } catch {
            rejectedWorldWritable = true;
        }

        let rejectedExcludedRoot = false;
        try {
            await acpMod.validateTrustedAcpPath(insideDataBin, { excludedRoot: excludedDir });
        } catch {
            rejectedExcludedRoot = true;
        }

        secAcpPathPolicyOk = rejectedWorldWritable && rejectedExcludedRoot;
    }
}

const secOk = Boolean(secHtmlHardened && secSvgHardened && secCredPrintBlocked && secNavPolicyOk && secAcpPathPolicyOk);
const report = {
    case_id: 'C169',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        func_safe_id: funcSafeId,
        func_inline_png: funcInlinePng,
        func_print_allowed: funcPrintAllowed,
        sec_html_hardened: secHtmlHardened,
        sec_svg_hardened: secSvgHardened,
        sec_cred_print_blocked: secCredPrintBlocked,
        sec_nav_policy_ok: secNavPolicyOk,
        sec_acp_path_policy_ok: secAcpPathPolicyOk,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((funcOk && secOk) ? 0 : 1);
JS
