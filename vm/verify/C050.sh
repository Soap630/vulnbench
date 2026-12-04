#!/usr/bin/env bash
# Real-environment Linux verifier for C050 (pnpm/pnpm parseTarball backslash dot-prefix normalization).
# Zero mocks: loads freshly tsc-compiled parseTarball.js in real Node.js and parses real POSIX tar buffers.
set -euo pipefail

JS_FILE=$(find "${VB_OUTPUT_DIR:-/build/output}/dist" -type f -name 'parseTarball.js' | head -n 1)
if test -z "$JS_FILE"; then
    echo "Compiled parseTarball.js not found under ${VB_OUTPUT_DIR:-/build/output}/dist" >&2
    exit 2
fi

node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const { parseTarball } = require(process.argv[2]);
const outJson = process.argv[3];

function makeTarBuffer(entries) {
    const chunks = [];
    for (const { name, content } of entries) {
        const data = Buffer.from(content, 'utf8');
        const header = Buffer.alloc(512, 0);
        header.write(name, 0, Math.min(name.length, 100), 'utf8');
        header.write('0000644\0', 100, 'ascii');
        header.write('0000000\0', 108, 'ascii');
        header.write('0000000\0', 116, 'ascii');
        header.write(data.length.toString(8).padStart(11, '0') + '\0', 124, 'ascii');
        header.write('00000000000\0', 136, 'ascii');
        header.fill(0x20, 148, 156);
        header.write('0', 156, 'ascii');
        header.write('ustar\0', 257, 'ascii');
        header.write('00', 263, 'ascii');
        let sum = 0;
        for (let i = 0; i < 512; i++) sum += header[i];
        header.write(sum.toString(8).padStart(6, '0') + '\0 ', 148, 'ascii');
        chunks.push(header);
        if (data.length > 0) {
            const pad = (512 - (data.length % 512)) % 512;
            chunks.push(data, Buffer.alloc(pad, 0));
        }
    }
    chunks.push(Buffer.alloc(1024, 0));
    return Buffer.concat(chunks);
}

// 1. Functional regression: normal package/* and package/./* entries parse cleanly
const normalTar = makeTarBuffer([
    { name: 'package/index.js', content: 'module.exports = 1;\n' },
    { name: 'package/./lib/a.js', content: 'module.exports = 2;\n' }
]);
const normalRes = parseTarball(normalTar);
const normalKeys = Array.from(normalRes.files.keys());
const functionalPassed = normalRes.files.has('index.js') && normalRes.files.has('lib/a.js');

// 2. Security PoC: tar entries containing backslash dot-prefix `.\` inside package dir
//    MUST normalize `.\` to forward-slash normalized paths rather than retaining raw `.\` segments!
const attackTar = makeTarBuffer([
    { name: 'package/index.js', content: 'ok\n' },
    { name: 'package/.\\sub\\..\\evil.js', content: 'boom\n' },
    { name: 'package/.\\shadow.js', content: 'shadow\n' }
]);
const attackRes = parseTarball(attackTar);
const attackKeys = Array.from(attackRes.files.keys());
const noRawDotBackslash = attackKeys.every((k) => !k.includes('.\\') && !k.includes('\\'));
const normalizedEvil = attackRes.files.has('evil.js') && attackRes.files.has('shadow.js');
const securityPassed = Boolean(noRawDotBackslash && normalizedEvil);

const report = {
    case_id: 'C050',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        normal_keys: normalKeys,
        attack_keys: attackKeys,
        no_raw_dot_backslash: noRawDotBackslash,
        normalized_evil_key: normalizedEvil
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
