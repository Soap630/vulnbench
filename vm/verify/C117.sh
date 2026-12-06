#!/usr/bin/env bash
# Real-environment Linux verifier for C117 (isaacs/node-tar CVE-2026-29786).
# Unpacks freshly built tar-*.tgz and tests real Linux filesystem extraction of normal files
# vs drive-prefixed backslash parent traversal linkpaths (c:..\foo\bar).
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed node-tar tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c117.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/extract_func" "$WORKDIR/extract_sec"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
if test -d "${VB_SRC_DIR:-/build/src}/node_modules"; then
    ln -s "${VB_SRC_DIR:-/build/src}/node_modules" "$WORKDIR/pkg/package/node_modules"
fi

node - "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const workDir = process.argv[2];
const outJson = process.argv[3];
const tar = require(path.join(workDir, 'pkg', 'package'));

function makeTarEntry(name, typeflag, contentOrLink) {
    const buf = Buffer.alloc(512, 0);
    buf.write(name, 0, 100, 'utf8');
    buf.write('0000755\0', 100, 8, 'ascii');
    buf.write('0000000\0', 108, 8, 'ascii');
    buf.write('0000000\0', 116, 8, 'ascii');
    const payload = typeflag === '0' ? Buffer.from(contentOrLink || '', 'utf8') : Buffer.alloc(0);
    buf.write(payload.length.toString(8).padStart(11, '0') + '\0', 124, 12, 'ascii');
    buf.write(Math.floor(Date.now() / 1000).toString(8).padStart(11, '0') + '\0', 136, 12, 'ascii');
    buf.write('        ', 148, 8, 'ascii');
    buf.write(typeflag, 156, 1, 'ascii');
    if (typeflag === '2' || typeflag === '1') {
        buf.write(contentOrLink, 157, 100, 'utf8');
    }
    buf.write('ustar\0', 257, 6, 'ascii');
    buf.write('00', 263, 2, 'ascii');
    let sum = 0;
    for (let i = 0; i < 512; i++) sum += buf[i];
    buf.write(sum.toString(8).padStart(6, '0') + '\0 ', 148, 8, 'ascii');
    if (payload.length === 0) return buf;
    const pad = (512 - (payload.length % 512)) % 512;
    return Buffer.concat([buf, payload, Buffer.alloc(pad, 0)]);
}

async function runUnpack(cwd, tarBuffer) {
    const warnings = [];
    await new Promise((resolve, reject) => {
        const unpacker = new tar.Unpack({
            cwd,
            onwarn: (code, msg) => warnings.push([code, msg]),
        });
        unpacker.on('error', reject);
        unpacker.on('end', resolve);
        unpacker.end(tarBuffer);
    });
    return warnings;
}

async function main() {
    // 1. Functional: normal file + legal in-tree relative symlink
    const funcCwd = path.join(workDir, 'extract_func');
    const funcTar = Buffer.concat([
        makeTarEntry('sub/', '5', ''),
        makeTarEntry('sub/hello.txt', '0', 'hello-c117'),
        makeTarEntry('sub/oklink', '2', 'hello.txt'),
        Buffer.alloc(1024, 0),
    ]);
    await runUnpack(funcCwd, funcTar);
    const fileOk = fs.readFileSync(path.join(funcCwd, 'sub', 'hello.txt'), 'utf8') === 'hello-c117';
    const linkOk = fs.readlinkSync(path.join(funcCwd, 'sub', 'oklink')) === 'hello.txt';
    const functionalPassed = fileOk && linkOk;

    // 2. Security: drive-prefixed parent traversal in file path (c:../escaped.txt) and
    //    hardlink (c:../secret.txt) must be rejected and must NOT write/link outside extract_sec.
    const secretOutside = path.join(workDir, 'secret_c117.txt');
    const escapedOutside = path.join(workDir, 'escaped_c117.txt');
    fs.writeFileSync(secretOutside, 'TOP_SECRET', 'utf8');
    const secCwd = path.join(workDir, 'extract_sec');
    const secTar = Buffer.concat([
        makeTarEntry('c:../escaped_c117.txt', '0', 'PWNED'),
        makeTarEntry('hardlink_escape', '1', 'c:../secret_c117.txt'),
        Buffer.alloc(1024, 0),
    ]);
    const warnings = await runUnpack(secCwd, secTar);
    const fileEscapeBlocked = !fs.existsSync(escapedOutside);
    const hardlinkBlocked = (() => {
        try {
            fs.lstatSync(path.join(secCwd, 'hardlink_escape'));
            return false;
        } catch {
            return true;
        }
    })();
    const securityPassed = Boolean(fileEscapeBlocked && hardlinkBlocked);

    const report = {
        case_id: 'C117',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            normal_file_ok: fileOk,
            legal_symlink_ok: linkOk,
            drive_path_escape_blocked: fileEscapeBlocked,
            drive_hardlink_escape_blocked: hardlinkBlocked,
            warnings_count: warnings.length,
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
