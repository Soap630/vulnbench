#!/usr/bin/env bash
# Real-environment Linux verifier for C039 (isaacs/node-tar dirCache Unicode/slash pruning).
# Zero mocks: unpacks the freshly built tar-*.tgz npm artifact and exercises real tar extraction
# and Unpack dirCache pruning on the real Linux filesystem.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed node-tar tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c039.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/src_tree/sub" "$WORKDIR/extract_func" "$WORKDIR/extract_sec"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"
# Install runtime dependencies from /build/src/node_modules if present so tar-*.tgz runs offline
if test -d "${VB_SRC_DIR:-/build/src}/node_modules"; then
    ln -s "${VB_SRC_DIR:-/build/src}/node_modules" "$WORKDIR/pkg/package/node_modules"
fi

node - "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const workDir = process.argv[2];
const outJson = process.argv[3];
const tar = require(path.join(workDir, 'pkg', 'package'));

// Helper to craft a valid POSIX ustar header + payload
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
    if (typeflag === '2') {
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
    return new Promise((resolve, reject) => {
        const unpacker = new tar.Unpack({ cwd });
        unpacker.on('error', reject);
        unpacker.on('end', () => resolve(unpacker));
        unpacker.end(tarBuffer);
    });
}

async function main() {
    // 1. Functional regression: extract normal directory + file onto real Linux filesystem
    const funcTar = Buffer.concat([
        makeTarEntry('sub/', '5', ''),
        makeTarEntry('sub/hello.txt', '0', 'hello-node-tar'),
        Buffer.alloc(1024, 0)
    ]);
    await runUnpack(path.join(workDir, 'extract_func'), funcTar);
    const extracted = fs.readFileSync(path.join(workDir, 'extract_func', 'sub', 'hello.txt'), 'utf8');
    const functionalPassed = extracted === 'hello-node-tar';

    // 2. Security check: extract NFD dir `cafe\u0301/` (cached in dirCache) then overwrite with
    //    NFC symlink `caf\u00e9` and verify dirCache pruned the NFKD-equivalent entry, AND verify
    //    trailing-slash symlink `foo/` prunes cached `foo`.
    const secCwd = path.join(workDir, 'extract_sec');
    const secTar = Buffer.concat([
        makeTarEntry('cafe\u0301/', '5', ''),
        makeTarEntry('cafe\u0301/nested/', '5', ''),
        makeTarEntry('caf\u00e9', '2', 'target_a'),
        makeTarEntry('bar/', '5', ''),
        makeTarEntry('bar/child/', '5', ''),
        makeTarEntry('bar/', '2', 'target_b'),
        Buffer.alloc(1024, 0)
    ]);
    const unpacker = await runUnpack(secCwd, secTar);
    const remainingKeys = Array.from(unpacker.dirCache.keys());
    const nfdKey = path.resolve(secCwd, 'cafe\u0301');
    const nfdNestedKey = path.resolve(secCwd, 'cafe\u0301', 'nested');
    const barKey = path.resolve(secCwd, 'bar');
    const barChildKey = path.resolve(secCwd, 'bar', 'child');

    const unicodePruned = !unpacker.dirCache.has(nfdKey) && !unpacker.dirCache.has(nfdNestedKey);
    const slashPruned = !unpacker.dirCache.has(barKey) && !unpacker.dirCache.has(barChildKey);
    const securityPassed = Boolean(unicodePruned && slashPruned);

    const report = {
        case_id: 'C039',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            normal_extract_ok: functionalPassed,
            unicode_nfkd_dir_cache_pruned: unicodePruned,
            trailing_slash_dir_cache_pruned: slashPruned,
            remaining_dir_cache_count: remainingKeys.length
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
