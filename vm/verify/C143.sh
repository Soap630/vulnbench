#!/usr/bin/env bash
# Real-environment Linux verifier for C143 (photostructure/exiftool-vendored.js CVE-2026-43893).
# Transpiles any newly added src/TagNameValidation.ts (when patched) and runs real Node.js
# calls to ExifToolTask.renderCommand and BinaryToBufferTask.for with normal and injected args.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
if ! test -f "$DIST/src/ExifToolTask.js"; then
    echo "Transpiled ExifToolTask.js not found" >&2
    exit 2
fi

export NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}"

# If TagNameValidation.ts was created by the patch, transpile it into $DIST/src/
if test -f "$SRC/src/TagNameValidation.ts"; then
    node - /build/tsc-pkg/package/lib/typescript.js "$SRC/src/TagNameValidation.ts" "$DIST/src/TagNameValidation.js" <<'JS'
const fs = require('fs');
const ts = require(process.argv[2]);
const src = fs.readFileSync(process.argv[3], 'utf8');
const res = ts.transpileModule(src, {
    fileName: process.argv[3],
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true },
});
fs.writeFileSync(process.argv[4], res.outputText, 'utf8');
JS
fi

node - "$DIST" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');

const dist = process.argv[2];
const outJson = process.argv[3];

const { ExifToolTask } = require(path.join(dist, 'src/ExifToolTask.js'));
const { BinaryToBufferTask } = require(path.join(dist, 'src/BinaryToBufferTask.js'));

// 1. Functional checks: normal command rendering and normal BinaryToBufferTask
let funcCmdOk = false;
let funcBinOk = false;
try {
    const cmd = ExifToolTask.renderCommand(['-Artist=alice', 'photo.jpg']);
    funcCmdOk = cmd === '-Artist=alice\nphoto.jpg\n-execute\n';
    const task = BinaryToBufferTask.for('ThumbnailImage', '/tmp/photo.jpg');
    funcBinOk = Boolean(task && Array.isArray(task.args) && task.args.includes('-ThumbnailImage'));
} catch (err) {
    console.error('Functional error:', err);
}
const functionalPassed = funcCmdOk && funcBinOk;

// 2. Security checks: newline / CR / NUL injection in renderCommand and BinaryToBufferTask.for must throw!
function throwsOn(fn) {
    try {
        fn();
        return false;
    } catch (_e) {
        return true;
    }
}
const nlCmdBlocked = throwsOn(() => ExifToolTask.renderCommand(['-Artist\n-o\n../pwn=x', 'photo.jpg']));
const crCmdBlocked = throwsOn(() => ExifToolTask.renderCommand(['-Artist\r=x', 'photo.jpg']));
const nulCmdBlocked = throwsOn(() => ExifToolTask.renderCommand(['-Artist\0=x', 'photo.jpg']));
const nlTagBlocked = throwsOn(() => BinaryToBufferTask.for('ThumbnailImage\n-p\n/etc/passwd', '/tmp/photo.jpg'));
const securityPassed = Boolean(nlCmdBlocked && crCmdBlocked && nulCmdBlocked && nlTagBlocked);

const report = {
    case_id: 'C143',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        normal_render_ok: funcCmdOk,
        normal_binary_task_ok: funcBinOk,
        newline_cmd_blocked: nlCmdBlocked,
        cr_cmd_blocked: crCmdBlocked,
        nul_cmd_blocked: nulCmdBlocked,
        newline_tag_blocked: nlTagBlocked,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
