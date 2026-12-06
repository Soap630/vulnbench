#!/usr/bin/env bash
# Real-environment Linux verifier for C121 (SignalK/signalk-server CVE-2026-25228).
# Loads the freshly transpiled applicationData.js module with real lodash/json-patch/semver
# and exercises its Express route handlers against a real Linux temporary configPath.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
MOD="$DIST/src/interfaces/applicationData.js"
if ! test -f "$MOD"; then
    echo "Transpiled applicationData.js not found at $MOD" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c121.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

export NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}"

node - "$MOD" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const modPath = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const configDir = path.join(workDir, 'signalk-config');
fs.mkdirSync(configDir, { recursive: true });
fs.writeFileSync(path.join(workDir, 'outside.json'), JSON.stringify({ secret: 'top-secret' }), 'utf8');

const routes = {};
const app = {
    config: { configPath: configDir },
    get(route, handler) {
        const list = Array.isArray(route) ? route : [route];
        for (const r of list) routes['GET ' + r] = handler;
    },
    post(route, handler) {
        const list = Array.isArray(route) ? route : [route];
        for (const r of list) routes['POST ' + r] = handler;
    },
    securityStrategy: {
        isDummy: () => false,
        addAdminWriteMiddleware: () => {},
        addWriteMiddleware: () => {},
    },
};

const initMod = require(modPath);
const iface = (typeof initMod === 'function' ? initMod : initMod.default)(app);
if (iface && typeof iface.start === 'function') {
    iface.start();
}

function callRoute(method, routeKey, params, body, principal) {
    return new Promise((resolve) => {
        const handler = routes[method + ' ' + routeKey];
        if (!handler) {
            return resolve({ status: 500, body: 'missing route ' + routeKey });
        }
        let statusCode = 200;
        let finished = false;
        const done = (payload) => {
            if (!finished) {
                finished = true;
                resolve({ status: statusCode, body: payload });
            }
        };
        const res = {
            status(code) { statusCode = code; return this; },
            send(payload) { done(payload); return this; },
            json(payload) { done(payload); return this; },
            sendStatus(code) { statusCode = code; done(''); return this; },
        };
        const req = { params, body, query: {}, skPrincipal: { identifier: principal || 'alice' } };
        try {
            const ret = handler(req, res, (err) => {
                if (err) {
                    statusCode = 500;
                    done(String(err));
                }
            });
            if (ret && typeof ret.catch === 'function') {
                ret.catch((err) => { statusCode = 500; done(String(err)); });
            }
        } catch (err) {
            statusCode = 500;
            done(String(err));
        }
    });
}

async function main() {
    const globalRoute = '/signalk/v1/applicationData/global/:appid/:version';
    const userRoute = '/signalk/v1/applicationData/user/:appid/:version';

    // 1. Functional: save & read normal global app data
    const rPost = await callRoute('POST', globalRoute, { appid: 'demoapp', version: '1.0' }, { hello: 'world' });
    const rGet = await callRoute('GET', globalRoute, { appid: 'demoapp', version: '1.0' }, undefined);
    const savedFile = path.join(configDir, 'applicationData', 'global', 'demoapp', '1.0.0.json');
    const functionalPassed = (rPost.status === 200) && (rGet.status === 200) &&
        fs.existsSync(savedFile) && JSON.parse(fs.readFileSync(savedFile, 'utf8')).hello === 'world';

    // 2. Security: backslash in appid must be rejected with 400 (no file created)
    const rBs = await callRoute('POST', globalRoute, { appid: 'a\\..\\escaped', version: '1.0' }, { pwn: true });
    const bsRejected = rBs.status === 400;

    // 3. Security: traversal escaping configPath via user principal must NOT write outside configDir
    const probeDir = path.join(workDir, 'escaped_probe');
    fs.mkdirSync(probeDir, { recursive: true });
    const relUser = path.posix.relative(path.join(configDir, 'applicationData', 'users'), workDir);
    const rEsc = await callRoute(
        'POST',
        userRoute,
        { appid: 'escaped_probe', version: '1.0' },
        { pwned: true },
        relUser
    );
    const outsideWriteBlocked = !fs.existsSync(path.join(probeDir, '1.0.0.json'));

    const securityPassed = Boolean(bsRejected && outsideWriteBlocked);
    const report = {
        case_id: 'C121',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            normal_save_and_read_ok: functionalPassed,
            backslash_appid_rejected: bsRejected,
            outside_config_write_blocked: outsideWriteBlocked,
            bs_status: rBs.status,
            escape_status: rEsc.status,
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
