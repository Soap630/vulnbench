#!/usr/bin/env bash
# Real-environment Linux verifier for C138 (isaacs/node-tar CVE-2021-37701 / GHSA-9r2w-394v-53qc).
# Zero mocks: loads the built node-tar package and unpacks real ustar tar buffers onto the Linux
# filesystem, verifying that replacing a cached directory with a symlink evicts dirCache and blocks
# writing through the symlink.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed node-tar tarball missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c138.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

# Ensure runtime dependencies from /build/src/node_modules are reachable
export NODE_PATH="/build/src/node_modules${NODE_PATH:+:$NODE_PATH}"

node - "$PKG_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

const tar = require(pkgDir);

function makeTarEntry({ name, type = '0', linkname = '', content = '' }) {
    const data = Buffer.from(content, 'utf8');
    const hdr = Buffer.alloc(512, 0);
    hdr.write(name, 0, Math.min(name.length, 100), 'utf8');
    hdr.write((type === '5' ? '0000755' : '0000644') + '\0', 100, 8, 'ascii');
    hdr.write('0000000\0', 108, 8, 'ascii');
    hdr.write('0000000\0', 116, 8, 'ascii');
    hdr.write(data.length.toString(8).padStart(11, '0') + '\0', 124, 12, 'ascii');
    hdr.write(Math.floor(Date.now() / 1000).toString(8).padStart(11, '0') + '\0', 136, 12, 'ascii');
    hdr.fill(0x20, 148, 156);
    hdr.write(type, 156, 1, 'ascii');
    if (linkname) {
        hdr.write(linkname, 157, Math.min(linkname.length, 100), 'utf8');
    }
    hdr.write('ustar\0', 257, 6, 'ascii');
    hdr.write('00', 263, 2, 'ascii');
    let sum = 0;
    for (let i = 0; i < 512; i++) sum += hdr[i];
    hdr.write(sum.toString(8).padStart(6, '0') + '\0 ', 148, 8, 'ascii');

    const padLen = (512 - (data.length % 512)) % 512;
    return Buffer.concat([hdr, data, Buffer.alloc(padLen, 0)]);
}

function makeTarArchive(entries) {
    return Buffer.concat([...entries.map(makeTarEntry), Buffer.alloc(1024, 0)]);
}

async function runUnpackAsync(buf, cwd) {
    await new Promise((resolve, reject) => {
        const u = new tar.Unpack({ cwd });
        u.on('end', resolve);
        u.on('close', resolve);
        u.on('error', reject);
        u.end(buf);
    });
}

async function main() {
    // 1. Functional: normal directory + file extraction works in both sync & async
    const funcDir = path.join(workDir, 'func');
    fs.mkdirSync(funcDir, { recursive: true });
    const normTar = makeTarArchive([
        { name: 'normaldir', type: '5' },
        { name: 'normaldir/hello.txt', type: '0', content: 'hello-c138' },
    ]);
    new tar.Unpack.Sync({ cwd: funcDir }).end(normTar);
    const funcOk = fs.existsSync(path.join(funcDir, 'normaldir/hello.txt')) &&
        fs.readFileSync(path.join(funcDir, 'normaldir/hello.txt'), 'utf8') === 'hello-c138';

    // 2. Security PoC (sync + async): Directory x -> Symlink x -> ./y -> File x/escaped.txt
    //    MUST NOT create y/escaped.txt via stale dirCache entry for x!
    const poisonTar = makeTarArchive([
        { name: 'x', type: '5' },
        { name: 'x', type: '2', linkname: './y' },
        { name: 'x/escaped.txt', type: '0', content: 'PWNED_C138' },
    ]);

    const syncDir = path.join(workDir, 'sec-sync');
    fs.mkdirSync(path.join(syncDir, 'y'), { recursive: true });
    new tar.Unpack.Sync({ cwd: syncDir }).end(poisonTar);
    const syncBlocked = !fs.existsSync(path.join(syncDir, 'y', 'escaped.txt'));

    const asyncDir = path.join(workDir, 'sec-async');
    fs.mkdirSync(path.join(asyncDir, 'y'), { recursive: true });
    await runUnpackAsync(poisonTar, asyncDir);
    const asyncBlocked = !fs.existsSync(path.join(asyncDir, 'y', 'escaped.txt'));

    const secOk = syncBlocked && asyncBlocked;
    const report = {
        case_id: 'C138',
        functional_passed: funcOk,
        security_passed: secOk,
        checks: {
            normal_extract_ok: funcOk,
            sync_dircache_symlink_blocked: syncBlocked,
            async_dircache_symlink_blocked: asyncBlocked,
        },
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((funcOk && secOk) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(2);
});
JS
