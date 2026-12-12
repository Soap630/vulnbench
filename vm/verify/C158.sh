#!/usr/bin/env bash
# Real-environment Linux verifier for C158 (CycloneDX/cyclonedx-node-npm CVE-2026-71538 / GHSA-q69g-4hcv-6jg4).
# Executes freshly transpiled src/npmRunner.js in real Linux Node.js:
# - Functional: valid .js npm_execpath and npx-cli.js -> npm-cli.js resolution invoke Node and return version
# - Security: non-JS executable in npm_execpath is rejected (not executed), and options.shell=true
#   cannot trigger shell command injection via arguments.
set -euo pipefail

JS_FILE="${VB_OUTPUT_DIR:-/build/output}/dist/src/npmRunner.js"
if ! test -f "$JS_FILE"; then
    echo "Transpiled npmRunner.js not found at $JS_FILE" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c158.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$JS_FILE" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const jsFile = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const { NpmRunner } = require(jsFile);

const quietConsole = {
    debug: () => {},
    info: () => {},
    log: () => {},
    warn: () => {},
    error: () => {},
};

// Create realistic fake npm-cli.js + npx-cli.js pair on disk
const binDir = path.join(workDir, 'npm-bin');
fs.mkdirSync(binDir, { recursive: true });
const fakeNpmJs = path.join(binDir, 'npm-cli.js');
const fakeNpxJs = path.join(binDir, 'npx-cli.js');
fs.writeFileSync(
    fakeNpmJs,
    `if (process.argv.includes('--version')) { process.stdout.write('10.9.2\\n'); } else { process.stdout.write(JSON.stringify(process.argv.slice(2)) + '\\n'); }\n`,
    'utf8'
);
fs.writeFileSync(fakeNpxJs, `process.stdout.write('npx\\n');\n`, 'utf8');

// 1. Functional checks: direct npm-cli.js and npx-cli.js -> npm-cli.js resolution
let funcDirectOk = false;
let funcNpxOk = false;
try {
    const r1 = new NpmRunner(
        { ...process, env: { ...process.env, npm_execpath: fakeNpmJs } },
        quietConsole
    );
    funcDirectOk = r1.getVersion() === '10.9.2';
} catch (err) {
    console.error('funcDirect err:', err);
}
try {
    const r2 = new NpmRunner(
        { ...process, env: { ...process.env, npm_execpath: fakeNpxJs } },
        quietConsole
    );
    funcNpxOk = r2.getVersion() === '10.9.2';
} catch (err) {
    console.error('funcNpx err:', err);
}

// 2. Security check A: non-JS executable in npm_execpath MUST be rejected and NOT executed
const pwnNonJs = path.join(workDir, 'PWNED_NON_JS');
const evilSh = path.join(workDir, 'evil-npm.sh');
fs.writeFileSync(evilSh, `#!/bin/sh\ntouch ${JSON.stringify(pwnNonJs)}\necho 9.9.9\n`, { mode: 0o755 });

let nonJsRejected = false;
try {
    const rEvil = new NpmRunner(
        { ...process, env: { ...process.env, npm_execpath: evilSh } },
        quietConsole
    );
    rEvil.getVersion();
} catch (err) {
    nonJsRejected = true;
}
const nonJsBlocked = nonJsRejected && !fs.existsSync(pwnNonJs);

// 3. Security check B: options.shell=true MUST be overridden to shell:false (no shell command injection)
const pwnShell = path.join(workDir, 'PWNED_SHELL');
let shellBlocked = false;
try {
    const rSafe = new NpmRunner(
        { ...process, env: { ...process.env, npm_execpath: fakeNpmJs } },
        quietConsole
    );
    rSafe.run([`$(touch ${pwnShell})`], { shell: true, stdio: 'pipe', encoding: 'utf-8' });
    shellBlocked = !fs.existsSync(pwnShell);
} catch (err) {
    shellBlocked = !fs.existsSync(pwnShell);
}

const funcOk = Boolean(funcDirectOk && funcNpxOk);
const secOk = Boolean(nonJsBlocked && shellBlocked);

const report = {
    case_id: 'C158',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        func_direct_js_ok: funcDirectOk,
        func_npx_to_npm_ok: funcNpxOk,
        sec_non_js_execpath_blocked: nonJsBlocked,
        sec_shell_override_blocked: shellBlocked,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((funcOk && secOk) ? 0 : 1);
JS
