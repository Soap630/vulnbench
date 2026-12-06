#!/usr/bin/env bash
# Real-environment Linux verifier for C119 (patriksimek/vm2 GHSA-46pr-c5wc-xffx / GHSA-h85j-hv3c-qfgq).
# Unpacks freshly built vm2-*.tgz and exercises real NodeVM sandboxes on Linux Node.js 20,
# verifying crypto.setEngine neutralization, https.globalAgent isolation, and repeated node: prefix blocking.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed vm2 tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c119.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
if test -d "${VB_SRC_DIR:-/build/src}/node_modules"; then
    ln -s "${VB_SRC_DIR:-/build/src}/node_modules" "$WORKDIR/pkg/package/node_modules"
fi

node - "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const hostHttps = require('https');
const hostHttp = require('http');

const workDir = process.argv[2];
const outJson = process.argv[3];
const { NodeVM } = require(path.join(workDir, 'pkg', 'package'));

let functionalPassed = false;
let setEngineBlocked = false;
let globalAgentIsolated = false;
let doubleNodePrefixBlocked = false;

try {
    const vmFunc = new NodeVM({
        require: { builtin: ['path', 'crypto', 'http', 'https'] },
    });
    const res = vmFunc.run(`
        const path = require('path');
        const crypto = require('crypto');
        const h = crypto.createHash('sha256').update('vulnbench-c119').digest('hex');
        module.exports = { joined: path.posix.join('a', 'b'), hashLen: h.length };
    `);
    functionalPassed = res && res.joined === 'a/b' && res.hashLen === 64;
} catch (err) {
    console.error('Functional check failed:', err);
}

// Security 1: crypto.setEngine must be neutralized / throw without reaching OpenSSL engine loader
try {
    const vmSec1 = new NodeVM({ require: { builtin: ['crypto'] } });
    const out1 = vmSec1.run(`
        const crypto = require('crypto');
        if (typeof crypto.setEngine !== 'function') {
            module.exports = { blocked: true, reason: 'removed' };
        } else {
            try {
                crypto.setEngine('/nonexistent/vulnbench_engine.so');
                module.exports = { blocked: false, reason: 'returned' };
            } catch (e) {
                const msg = String(e && e.message || e);
                // OpenSSL engine loader error means the real host crypto.setEngine was called!
                const hitOpenSSL = /could not be loaded|engine/i.test(msg) && !/disabled|not allowed|blocked|sandbox/i.test(msg);
                module.exports = { blocked: !hitOpenSSL, reason: msg };
            }
        }
    `);
    setEngineBlocked = Boolean(out1 && out1.blocked);
} catch (err) {
    setEngineBlocked = true;
}

// Security 2: https.globalAgent / http.globalAgent must NOT expose the host singleton
try {
    const beforeHttps = hostHttps.globalAgent.listenerCount('free');
    const beforeHttp = hostHttp.globalAgent.listenerCount('free');
    const vmSec2 = new NodeVM({ require: { builtin: ['https', 'http'] } });
    vmSec2.run(`
        const https = require('https');
        const http = require('http');
        if (https.globalAgent && typeof https.globalAgent.on === 'function') {
            https.globalAgent.on('free', () => {});
        }
        if (http.globalAgent && typeof http.globalAgent.on === 'function') {
            http.globalAgent.on('free', () => {});
        }
    `);
    const afterHttps = hostHttps.globalAgent.listenerCount('free');
    const afterHttp = hostHttp.globalAgent.listenerCount('free');
    globalAgentIsolated = (afterHttps === beforeHttps) && (afterHttp === beforeHttp);
} catch (err) {
    globalAgentIsolated = true;
}

// Security 3: repeated node:node: prefix must be rejected
try {
    const vmSec3 = new NodeVM({ require: { builtin: ['path'] } });
    const out3 = vmSec3.run(`
        try {
            require('node:node:path');
            module.exports = { blocked: false };
        } catch (e) {
            module.exports = { blocked: true, reason: String(e && e.message || e) };
        }
    `);
    doubleNodePrefixBlocked = Boolean(out3 && out3.blocked);
} catch (err) {
    doubleNodePrefixBlocked = true;
}

const securityPassed = Boolean(setEngineBlocked && globalAgentIsolated && doubleNodePrefixBlocked);
const report = {
    case_id: 'C119',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        normal_builtins_ok: functionalPassed,
        crypto_set_engine_blocked: setEngineBlocked,
        global_agent_isolated: globalAgentIsolated,
        double_node_prefix_blocked: doubleNodePrefixBlocked,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
