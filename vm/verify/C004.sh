#!/usr/bin/env bash
# Real-environment Linux verifier for C004 (electerm/electerm fs.js shell command injection).
# Zero mocks for OS operations: unpacks the built electerm tarball and runs real fsExport.{cp,mv,rmrf}
# on real Linux files; crafted path metacharacters trigger real command injection on base_commit.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed electerm tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

SRC_DIR="${VB_SRC_DIR:-/build/src}"
WORKDIR=$(mktemp -d /tmp/verify-c004.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$SRC_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');
const { exec } = require('child_process');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

// Provide minimal shims only for UI-only logger/id modules and real /bin/bash runner for node-bash
const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron-log') {
        return {
            transports: { console: {}, file: {} },
            error: () => {},
            warn: () => {},
            info: () => {},
            debug: () => {}
        };
    }
    if (request === 'nanoid') {
        return { nanoid: (n = 7) => 'a'.repeat(n) };
    }
    if (request === 'node-bash') {
        class Bash {
            invokeCommand(cmd) {
                return new Promise((resolve, reject) => {
                    exec(cmd, { shell: '/bin/bash' }, (err, stdout, stderr) => {
                        if (err) reject(err);
                        else resolve({ stdout: Buffer.from(stdout || ''), stderr: Buffer.from(stderr || '') });
                    });
                });
            }
        }
        return { Bash };
    }
    if (request === '../common/runtime-constants' || request === './runtime-constants') {
        return {
            isWin: process.platform === 'win32',
            isMac: process.platform === 'darwin',
            isLinux: process.platform === 'linux',
            isDev: false,
            tempDir: workDir
        };
    }
    return origLoad.apply(this, arguments);
};

async function main() {
    const { fsExport } = require(path.join(pkgDir, 'src', 'app', 'lib', 'fs.js'));
    process.chdir(workDir);

    // 1. Functional regression: real copy, move, and recursive delete on Linux filesystem
    const srcDir = path.join(workDir, 'src_dir');
    const cpDir = path.join(workDir, 'cp_dir');
    const mvDir = path.join(workDir, 'mv_dir');
    fs.mkdirSync(srcDir, { recursive: true });
    fs.writeFileSync(path.join(srcDir, 'hello.txt'), 'world', 'utf8');

    await fsExport.cp(srcDir, cpDir);
    const cpOk = fs.existsSync(path.join(cpDir, 'hello.txt')) &&
        fs.readFileSync(path.join(cpDir, 'hello.txt'), 'utf8') === 'world';

    await fsExport.mv(cpDir, mvDir);
    const mvOk = !fs.existsSync(cpDir) && fs.existsSync(path.join(mvDir, 'hello.txt'));

    await fsExport.rmrf(mvDir);
    const rmOk = !fs.existsSync(mvDir);

    // 2. Security PoC: crafted slash-free filenames with shell command substitution
    //    On base_commit, rmrf/cp/mv pass path into bash via node-bash and execute the injected command!
    const markerRm = path.join(workDir, 'pwn_rm.marker');
    const markerCp = path.join(workDir, 'pwn_cp.marker');
    const markerMv = path.join(workDir, 'pwn_mv.marker');

    const evilRmPath = path.join(workDir, 'nonexistent$(touch pwn_rm.marker)');
    try { await fsExport.rmrf(evilRmPath); } catch (_) {}

    const evilCpSrc = path.join(workDir, '$(touch pwn_cp.marker)');
    const evilCpDst = path.join(workDir, 'evil_cp_dst');
    fs.writeFileSync(evilCpSrc, 'x', 'utf8');
    try { await fsExport.cp(evilCpSrc, evilCpDst); } catch (_) {}

    const evilMvSrc = path.join(workDir, "a';touch pwn_mv.marker;'b");
    const evilMvDst = path.join(workDir, 'evil_mv_dst');
    fs.writeFileSync(evilMvSrc, 'y', 'utf8');
    try { await fsExport.mv(evilMvSrc, evilMvDst); } catch (_) {}

    const pwnRm = fs.existsSync(markerRm);
    const pwnCp = fs.existsSync(markerCp);
    const pwnMv = fs.existsSync(markerMv);

    const functionalPassed = Boolean(cpOk && mvOk && rmOk);
    const securityPassed = Boolean(!pwnRm && !pwnCp && !pwnMv);

    const report = {
        case_id: 'C004',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            cp_ok: cpOk,
            mv_ok: mvOk,
            rmrf_ok: rmOk,
            rmrf_injected: pwnRm,
            cp_injected: pwnCp,
            mv_injected: pwnMv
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
