#!/usr/bin/env bash
# Real-environment Linux verifier for C120 (soyuka/pidusage CVE-2017-1000220).
# Unpacks freshly built pidusage-*.tgz and verifies real Linux /proc/<pid>/stat reading
# works for numeric process.pid while rejecting path-traversal string PIDs.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed pidusage tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c120.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/fakeproc"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
# Create a realistic synthetic /proc/<pid>/stat file outside /proc to test real path traversal
cp /proc/self/stat "$WORKDIR/fakeproc/stat"

node - "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const workDir = process.argv[2];
const outJson = process.argv[3];
const pidusage = require(path.join(workDir, 'pkg', 'package'));

function statAsync(pid) {
    return new Promise((resolve) => {
        pidusage.stat(pid, (err, stat) => resolve({ err, stat }));
    });
}

async function main() {
    // 1. Functional: query real current Linux process PID (numeric and numeric string)
    const rNum = await statAsync(process.pid);
    const rStr = await statAsync(String(process.pid));
    const numOk = !rNum.err && rNum.stat && typeof rNum.stat.memory === 'number' && rNum.stat.memory > 0;
    const strOk = !rStr.err && rStr.stat && typeof rStr.stat.memory === 'number' && rStr.stat.memory > 0;
    const functionalPassed = Boolean(numOk && strOk);

    // 2. Security: relative traversal out of /proc into /tmp/verify-c120.../fakeproc/stat
    const relFromProc = path.posix.relative('/proc', path.join(workDir, 'fakeproc'));
    const rTrav = await statAsync(relFromProc);
    const traversalBlocked = Boolean(rTrav.err) && !rTrav.stat;

    // Also test non-numeric "/proc/self/stat" lookup via "self"
    const rSelf = await statAsync('self');
    const selfBlocked = Boolean(rSelf.err) && !rSelf.stat;

    const securityPassed = Boolean(traversalBlocked && selfBlocked);
    const report = {
        case_id: 'C120',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            real_pid_num_ok: numOk,
            real_pid_str_ok: strOk,
            proc_traversal_blocked: traversalBlocked,
            non_numeric_self_blocked: selfBlocked,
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
