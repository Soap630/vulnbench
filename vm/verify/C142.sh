#!/usr/bin/env bash
# Real-environment Linux verifier for C142 (denoland/deno CVE-2026-27190).
# Loads the freshly transpiled ext/node/polyfills/internal/child_process.js, invokes
# normalizeSpawnArguments with shell: true, and executes the resulting command via real /bin/sh!
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
MOD="$DIST/ext/node/polyfills/internal/child_process.js"
if ! test -f "$MOD"; then
    echo "Transpiled child_process.js not found at $MOD" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c142.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$MOD" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const cp = require('child_process');
const Module = require('module');

const modPath = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

// Provide minimal Deno internal polyfill shims required to load child_process.js in Node.js
const PRIMORDIALS = {
    ArrayIsArray: Array.isArray,
    ArrayPrototypeConcat: (a, ...b) => a.concat(...b),
    ArrayPrototypeFilter: (a, fn) => a.filter(fn),
    ArrayPrototypeForEach: (a, fn) => a.forEach(fn),
    ArrayPrototypeIncludes: (a, x) => a.includes(x),
    ArrayPrototypeJoin: (a, s) => a.join(s),
    ArrayPrototypeMap: (a, fn) => a.map(fn),
    ArrayPrototypePush: (a, ...x) => a.push(...x),
    ArrayPrototypeSlice: (a, s, e) => a.slice(s, e),
    ArrayPrototypeSort: (a, fn) => a.sort(fn),
    ArrayPrototypeUnshift: (a, ...x) => a.unshift(...x),
    Error,
    FunctionPrototypeBind: (fn, ...a) => fn.bind(...a),
    NumberIsInteger: Number.isInteger,
    ObjectAssign: Object.assign,
    ObjectEntries: Object.entries,
    ObjectHasOwn: Object.hasOwn,
    ObjectKeys: Object.keys,
    ObjectPrototypeHasOwnProperty: (o, k) => Object.prototype.hasOwnProperty.call(o, k),
    ObjectSetPrototypeOf: Object.setPrototypeOf,
    Promise,
    PromisePrototypeThen: (p, a, b) => p.then(a, b),
    RegExpPrototypeExec: (r, s) => r.exec(s),
    SafeArrayIterator: function (a) { return a; },
    SafeRegExp: RegExp,
    String,
    StringPrototypeCharCodeAt: (s, i) => s.charCodeAt(i),
    StringPrototypeEndsWith: (s, x) => s.endsWith(x),
    StringPrototypeIncludes: (s, x) => s.includes(x),
    StringPrototypeIndexOf: (s, x) => s.indexOf(x),
    StringPrototypeMatch: (s, r) => s.match(r),
    StringPrototypeReplace: (s, a, b) => s.replace(a, b),
    StringPrototypeSlice: (s, a, b) => s.slice(a, b),
    StringPrototypeSplit: (s, x) => s.split(x),
    StringPrototypeStartsWith: (s, x) => s.startsWith(x),
    StringPrototypeToLowerCase: (s) => s.toLowerCase(),
    StringPrototypeToUpperCase: (s) => s.toUpperCase(),
    StringPrototypeTrim: (s) => s.trim(),
    Symbol,
    TypeError,
};

const CORE_OPS = {
    op_node_translate_cli_args: (args) => ({ deno_args: args }),
    op_node_in_npm_package: () => false,
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'ext:core/mod.js') {
        return { core: { ops: CORE_OPS }, internals: {}, primordials: PRIMORDIALS };
    }
    if (request === 'ext:core/ops') {
        return CORE_OPS;
    }
    if (request === 'ext:deno_node/internal/primordials.mjs') {
        return PRIMORDIALS;
    }
    if (request.startsWith('ext:') || request.startsWith('node:')) {
        if (request === 'node:events') return require('events');
        if (request === 'node:stream') return require('stream');
        if (request === 'node:net') return require('net');
        if (request === 'node:path') return require('path');
        if (request === 'node:url') return require('url');
        if (request === 'node:process') return Object.assign({ __esModule: true, default: process }, process);
        if (request === 'node:buffer') return require('buffer');
        if (request === 'node:assert') return require('assert');
        if (request === 'node:os') return require('os');
        if (request === 'node:fs') return require('fs');
        return new Proxy({}, {
            get(_t, prop) {
                if (prop === 'validateString' || prop === 'validateObject' || prop === 'validateBoolean' ||
                    prop === 'validateArray' || prop === 'validateOneOf' || prop === 'validateAbortSignal' ||
                    prop === 'validateInt32' || prop === 'validateFunction') {
                    return () => {};
                }
                if (prop === 'isWindows') return false;
                if (prop === 'getValidatedPath') return (p) => String(p);
                if (prop === 'kEmptyObject') return Object.freeze(Object.create(null));
                if (prop === 'EventEmitter') return require('events').EventEmitter;
                if (prop === 'Readable' || prop === 'Writable' || prop === 'Stream') return require('stream')[prop];
                if (prop === 'codes') return { ERR_INVALID_ARG_TYPE: TypeError, ERR_INVALID_ARG_VALUE: RangeError };
                if (prop === 'isArrayBufferView') return ArrayBuffer.isView;
                return () => {};
            }
        });
    }
    return origLoad.apply(this, arguments);
};

// Provide minimal global Deno object
globalThis.Deno = {
    env: { get: (k) => process.env[k], toObject: () => ({ ...process.env }) },
    cwd: () => process.cwd(),
    execPath: () => process.execPath,
    build: { os: 'linux' },
};

const cpMod = require(modPath);
const normalize = cpMod.normalizeSpawnArguments;
if (typeof normalize !== 'function') {
    throw new Error('normalizeSpawnArguments not exported');
}

function runNormalized(file, args, opts) {
    const norm = normalize(file, args, opts);
    // Execute the exact shell file & args produced by normalizeSpawnArguments via real Linux /bin/sh!
    const res = cp.spawnSync(norm.file, norm.args.slice(1), { encoding: 'utf8' });
    return { norm, stdout: (res.stdout || '').trim(), status: res.status };
}

// 1. Functional checks: normal args + shell string command (no args)
const fNormal = runNormalized('echo', ['hello', 'world'], { shell: true });
const fShellStr = runNormalized('echo $((2 + 3))', [], { shell: true });
const functionalPassed = (fNormal.status === 0 && fNormal.stdout === 'hello world')
    && (fShellStr.status === 0 && fShellStr.stdout === '5');

// 2. Security checks: semicolon, $(), backtick, and newline injection in args must NOT execute!
const marker = path.join(workDir, 'pwned_marker');
const payloads = [
    `safe; touch ${marker}`,
    `$(touch ${marker})`,
    '`touch ' + marker + '`',
    `safe\ntouch ${marker}`,
];
let anyInjected = false;
for (const p of payloads) {
    try { fs.unlinkSync(marker); } catch {}
    runNormalized('echo', [p], { shell: true });
    if (fs.existsSync(marker)) {
        anyInjected = true;
        break;
    }
}
const securityPassed = !anyInjected;

const report = {
    case_id: 'C142',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        normal_args_ok: fNormal.stdout === 'hello world',
        shell_string_ok: fShellStr.stdout === '5',
        shell_injection_blocked: securityPassed,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
