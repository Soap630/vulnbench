#!/usr/bin/env bash
# Real-environment Linux verifier for C132 (truelockmc/streambert CVE-2026-52872).
# Unpacks built streambert tarball and exercises real src/ipc/subtitles.js with a real
# 12 MiB DEFLATE ZIP bomb and a normal subtitle ZIP to verify ZIP bomb rejection.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed streambert tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c132.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"
TMP_SUB="$WORKDIR/subtmp"
mkdir -p "$TMP_SUB"

TMPDIR="$TMP_SUB" node - "$PKG_DIR" "$WORKDIR" "$TMP_SUB" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const Module = require('module');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const tmpSub = process.argv[4];
const outJson = process.argv[5];

function makeDeflateZip(fileName, rawBuf) {
    const nameBuf = Buffer.from(fileName, 'utf8');
    const compBuf = zlib.deflateRawSync(rawBuf);
    const hdr = Buffer.alloc(30);
    hdr.writeUInt32LE(0x04034b50, 0);
    hdr.writeUInt16LE(20, 4);
    hdr.writeUInt16LE(0, 6);
    hdr.writeUInt16LE(8, 8); // DEFLATE
    hdr.writeUInt32LE(compBuf.length, 18);
    hdr.writeUInt32LE(rawBuf.length, 22);
    hdr.writeUInt16LE(nameBuf.length, 26);
    hdr.writeUInt16LE(0, 28);
    return Buffer.concat([hdr, nameBuf, compBuf]);
}

const handlers = new Map();
const electronStub = {
    app: { getPath: () => workDir },
    ipcMain: {
        handle: (ch, fn) => handlers.set(ch, fn),
        on: () => {},
    },
};
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') return electronStub;
    return origLoad.apply(this, arguments);
};

// 12 MiB of 'A' compresses to ~12 KiB via DEFLATE (exceeds 10 MiB limit!)
const bombRaw = Buffer.alloc(12 * 1024 * 1024, 0x41);
const zips = {
    '/normal.zip': makeDeflateZip('ok.srt', Buffer.from('1\n00:00:01,000 --> 00:00:02,000\nHi\n')),
    '/bomb.zip': makeDeflateZip('bomb.srt', bombRaw),
};

global.fetch = async (url) => {
    const u = new URL(url);
    const buf = zips[u.pathname];
    if (!buf) return { ok: false, status: 404, arrayBuffer: async () => new ArrayBuffer(0) };
    return {
        ok: true,
        status: 200,
        arrayBuffer: async () => buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength),
    };
};

async function main() {
    const subs = require(path.join(pkgDir, 'src', 'ipc', 'subtitles.js'));
    subs.register({ getDownloads: () => [], saveDownloads: () => {} });
    const getUrl = handlers.get('get-subtitle-url');
    if (typeof getUrl !== 'function') throw new Error('missing get-subtitle-url handler');

    // 1. Functional: normal DEFLATE subtitle extracts cleanly
    const rNorm = await getUrl({}, { fileId: 'subdl_1_/normal.zip' });
    const normPath = rNorm && rNorm.url ? rNorm.url.replace(/^file:\/\//, '') : '';
    const functionalPassed = Boolean(
        rNorm && rNorm.ok && fs.existsSync(normPath) && fs.readFileSync(normPath, 'utf8').includes('Hi')
    );

    // 2. Security: 12 MiB DEFLATE ZIP bomb must be rejected (ok === false)
    const rBomb = await getUrl({}, { fileId: 'subdl_1_/bomb.zip' });
    const securityPassed = Boolean(!rBomb || !rBomb.ok);

    const report = {
        case_id: 'C132',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            normal_deflate_subtitle_ok: functionalPassed,
            zip_bomb_12mib_rejected: securityPassed,
            bomb_result_ok: Boolean(rBomb && rBomb.ok),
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
