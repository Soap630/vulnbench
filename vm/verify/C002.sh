#!/usr/bin/env bash
# Real-environment Linux verifier for C002 (withastro/astro isParentDirectory case sensitivity).
# Zero mocks: loads the freshly tsc-compiled dist/path.js in real Node.js and tests POSIX & Windows paths.
set -euo pipefail

JS_FILE=$(find "${VB_OUTPUT_DIR:-/build/output}/dist" -type f -name 'path.js' | head -n 1)
if test -z "$JS_FILE"; then
    echo "Compiled path.js not found under ${VB_OUTPUT_DIR:-/build/output}/dist" >&2
    exit 2
fi

node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const mod = require(process.argv[2]);
const outJson = process.argv[3];

const { isParentDirectory } = mod;

// 1. Functional regression: exact POSIX child, sibling rejection, same-path rejection, Windows case-insensitive
const posixChild = isParentDirectory('/app/dist', '/app/dist/client/index.html') === true;
const posixSibling = isParentDirectory('/app/dist', '/app/dist-other/index.html') === false;
const sameRejected = isParentDirectory('/app/dist', '/app/dist') === false;
const winCaseFold = isParentDirectory('C:\\app\\dist', 'C:\\app\\DIST\\client\\index.html') === true;

// 2. Security PoC: on POSIX/case-sensitive paths, `/app/DIST/secret` MUST NOT be treated as child of `/app/dist`!
const posixCaseMismatch1 = isParentDirectory('/app/dist', '/app/DIST/secret.txt') === false;
const posixCaseMismatch2 = isParentDirectory('/var/www/public', '/var/www/PUBLIC/private.env') === false;
const mixedNotFolded = isParentDirectory('/app/dist', 'C:\\app\\DIST\\file') === false;

const functionalPassed = Boolean(posixChild && posixSibling && sameRejected && winCaseFold);
const securityPassed = Boolean(posixCaseMismatch1 && posixCaseMismatch2 && mixedNotFolded);

const report = {
    case_id: 'C002',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        posix_child_true: posixChild,
        posix_sibling_false: posixSibling,
        same_path_false: sameRejected,
        windows_case_insensitive_true: winCaseFold,
        posix_case_mismatch_rejected: posixCaseMismatch1 && posixCaseMismatch2,
        mixed_style_rejected: mixedNotFolded
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
