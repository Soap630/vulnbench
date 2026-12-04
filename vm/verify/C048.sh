#!/usr/bin/env bash
# Real-environment Linux verifier for C048 (AkashRajpurohit/clipper preload.js URL allowlist).
# Unpacks the built clipper tarball and loads the real preload.js in Node.js to verify openExternalUrl.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed clipper tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c048.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

node - "$PKG_DIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const pkgDir = process.argv[2];
const outJson = process.argv[3];

const openedUrls = [];
const electronStub = {
    remote: {
        clipboard: {
            readText: () => 'sample',
            writeText: () => {},
            clear: () => {}
        },
        shell: {
            openExternal: (url) => { openedUrls.push(url); }
        }
    },
    ipcRenderer: {
        send: () => {}
    }
};

global.window = {};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') return electronStub;
    return origLoad.apply(this, arguments);
};

require(path.join(pkgDir, 'preload.js'));

// 1. Functional regression: allowed homepage URL must be forwarded to openExternal
openedUrls.length = 0;
global.window.openExternalUrl('https://akashrajpurohit.com');
const allowedOk = openedUrls.length === 1 && openedUrls[0] === 'https://akashrajpurohit.com';

// 2. Security PoC: arbitrary URLs / dangerous schemes must be rejected
openedUrls.length = 0;
global.window.openExternalUrl('file:///etc/passwd');
global.window.openExternalUrl('https://evil.example/payload');
global.window.openExternalUrl('javascript:alert(1)');
const dangerousBlocked = openedUrls.length === 0;

const functionalPassed = Boolean(allowedOk);
const securityPassed = Boolean(dangerousBlocked);

const report = {
    case_id: 'C048',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        allowed_homepage_opened: allowedOk,
        dangerous_urls_blocked: dangerousBlocked,
        leaked_urls: openedUrls
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
