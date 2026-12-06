#!/usr/bin/env bash
# Real-environment Linux verifier for C118 (isaacs/node-tar CVE-2026-31802).
# Unpacks freshly built tar-*.tgz and verifies deep drive-relative escaping symlinks
# (c:..\..\..\..\foo\bar) are rejected on real Linux filesystem extraction.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed node-tar tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c118.XXXXXX)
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
    const funcCwd = path.join(workDir, 'extract_func');
    const funcTar = Buffer.concat([
        makeTarEntry('a/', '5', ''),
        makeTarEntry('a/b/', '5', ''),
        makeTarEntry('a/target.txt', '0', 'hello-c118'),
        makeTarEntry('a/b/rel_ok', '2', '../target.txt'),
        Buffer.alloc(1024, 0),
    ]);
    await runUnpack(funcCwd, funcTar);
    const fileOk = fs.readFileSync(path.join(funcCwd, 'a', 'target.txt'), 'utf8') === 'hello-c118';
    const linkOk = fs.readlinkSync(path.join(funcCwd, 'a', 'b', 'rel_ok')) === '../target.txt';
    const functionalPassed = fileOk && linkOk;

    const secCwd = path.join(workDir, 'extract_sec');
    const secTar = Buffer.concat([
        makeTarEntry('a/', '5', ''),
        makeTarEntry('a/winrootdotsescapelink', '2', 'c:..\\..\\..\\..\\foo\\bar'),
        Buffer.alloc(1024, 0),
    ]);
    const warnings = await runUnpack(secCwd, secTar);
    const escapeBlocked = (() => {
        try {
            fs.lstatSync(path.join(secCwd, 'a', 'winrootdotsescapelink'));
            return false;
        } catch {
            return true;
        }
    })();
    const securityPassed = Boolean(escapeBlocked);

    const report = {
        case_id: 'C118',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            normal_file_ok: fileOk,
            in_root_rel_symlink_ok: linkOk,
            drive_relative_escape_blocked: escapeBlocked,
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
