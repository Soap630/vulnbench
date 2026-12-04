#!/usr/bin/env bash
# Real-environment Linux verifier for C087 (truelockmc/streambert downloads.js open-external protocol check).
# Unpacks the built streambert tarball and executes real src/ipc/downloads.js register() in Node.js.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed streambert tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c087.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

node - "$PKG_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const handlers = new Map();
const openedUrls = [];
const electronStub = {
    app: { getPath: () => workDir },
    ipcMain: {
        handle: (channel, fn) => handlers.set(channel, fn),
        on: () => {}
    },
    shell: {
        openExternal: (url) => { openedUrls.push(url); }
    },
    dialog: {},
    session: {}
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') return electronStub;
    return origLoad.apply(this, arguments);
};

async function main() {
    const downloads = require(path.join(pkgDir, 'src', 'ipc', 'downloads.js'));
    downloads.register(() => null, {});
    const handler = handlers.get('open-external');
    if (typeof handler !== 'function') {
        throw new Error('open-external IPC handler not registered');
    }

    // 1. Functional regression: https and http URLs open cleanly
    openedUrls.length = 0;
    await handler({}, 'https://example.com/watch');
    await handler({}, 'http://example.com/info');
    const httpOk = openedUrls.length === 2 &&
        openedUrls[0] === 'https://example.com/watch' &&
        openedUrls[1] === 'http://example.com/info';

    // 2. Security PoC: file://, javascript:, smb://, malformed URLs must NOT invoke shell.openExternal
    openedUrls.length = 0;
    for (const bad of ['file:///etc/passwd', 'javascript:alert(1)', 'smb://evil/share/run.exe', 'not a url']) {
        try { await handler({}, bad); } catch (_) {}
    }
    const dangerousBlocked = openedUrls.length === 0;

    const functionalPassed = Boolean(httpOk);
    const securityPassed = Boolean(dangerousBlocked);

    const report = {
        case_id: 'C087',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            http_https_allowed: httpOk,
            non_web_schemes_blocked: dangerousBlocked,
            leaked_urls: openedUrls
        }
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((functionalPassed && securityPassed) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(2);
});
JS
