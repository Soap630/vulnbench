#!/usr/bin/env bash
# Real-environment Linux verifier for C131 (truelockmc/streambert CVE-2026-48046 / GHSA-vj74-r9xm-37mj).
# Unpacks built streambert tarball, loads real src/ipc/player.js in Node.js, and verifies that
# download-and-install-update rejects untrusted formats and redirects to untrusted hosts while
# allowing legitimate GitHub release downloads redirected to GitHub CDN hosts.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed streambert tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c131.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

node - "$PKG_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');
const EventEmitter = require('events');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const handlers = new Map();
const electronStub = {
    app: { getPath: () => workDir, getVersion: () => '2.4.0', quit: () => {} },
    ipcMain: {
        handle: (ch, fn) => handlers.set(ch, fn),
        on: () => {},
    },
    shell: { openExternal: async () => {}, openPath: async () => '' },
    dialog: { showOpenDialog: async () => ({ canceled: true }) },
};

const requestedUrls = [];
let redirectTarget = null;

function makeFakeGet(proto) {
    return function fakeGet(reqUrl, opts, cb) {
        if (typeof opts === 'function') { cb = opts; }
        requestedUrls.push(String(reqUrl));
        const req = new EventEmitter();
        req.destroy = () => {};
        process.nextTick(() => {
            const res = new EventEmitter();
            res.resume = () => {};
            if (String(reqUrl).includes('github.com/truelockmc/streambert/releases/download/')) {
                res.statusCode = 302;
                res.headers = { location: redirectTarget };
                cb(res);
            } else {
                // Return non-200 so updater does not actually invoke system installer
                res.statusCode = 418;
                res.headers = {};
                cb(res);
            }
        });
        return req;
    };
}

const httpsStub = { get: makeFakeGet('https') };
const httpStub = { get: makeFakeGet('http') };

const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') return electronStub;
    if (req === 'https' || req === 'node:https') return httpsStub;
    if (req === 'http' || req === 'node:http') return httpStub;
    return origLoad.apply(this, arguments);
};

async function main() {
    const player = require(path.join(pkgDir, 'src', 'ipc', 'player.js'));
    const mainWin = Object.assign(new EventEmitter(), { isDestroyed: () => false, webContents: { send: () => {} } });
    player.register(() => mainWin, { writeSecretMigration: () => {} });
    const dlHandler = handlers.get('download-and-install-update');
    if (typeof dlHandler !== 'function') throw new Error('missing download-and-install-update handler');

    const validUrl = 'https://github.com/truelockmc/streambert/releases/download/v2.4.0/streambert.deb';

    // 1. Functional: valid format + trusted GitHub URL redirecting to objects.githubusercontent.com reaches CDN
    requestedUrls.length = 0;
    redirectTarget = 'https://objects.githubusercontent.com/github-production-release-asset/streambert.deb';
    const rValid = await dlHandler({}, { url: validUrl, format: 'deb' });
    const validReachedCdn = requestedUrls.includes(validUrl) && requestedUrls.includes(redirectTarget);

    // 2. Security A: invalid format must be rejected BEFORE any HTTP request
    requestedUrls.length = 0;
    redirectTarget = 'https://objects.githubusercontent.com/pkg.deb';
    const rBadFmt = await dlHandler({}, { url: validUrl, format: '../../evil.sh' });
    const badFormatBlocked = Boolean(rBadFmt && rBadFmt.ok === false && requestedUrls.length === 0);

    // 3. Security B: redirect to untrusted external host MUST NOT be followed
    requestedUrls.length = 0;
    redirectTarget = 'https://evil.attacker.invalid/malware.deb';
    const rBadRedir = await dlHandler({}, { url: validUrl, format: 'deb' });
    const untrustedRedirectBlocked = Boolean(
        rBadRedir && rBadRedir.ok === false && !requestedUrls.includes(redirectTarget)
    );

    const functionalPassed = Boolean(validReachedCdn);
    const securityPassed = Boolean(badFormatBlocked && untrustedRedirectBlocked);

    const report = {
        case_id: 'C131',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            valid_github_cdn_redirect_allowed: validReachedCdn,
            invalid_format_blocked: badFormatBlocked,
            untrusted_redirect_host_blocked: untrustedRedirectBlocked,
        },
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
