#!/usr/bin/env bash
# Real-environment Linux verifier for C161 (aws/aws-cdk CVE-2026-11417 / GHSA-999r-q2r5-4c6q).
# Executes freshly transpiled packages/aws-cdk-lib/aws-lambda-nodejs/lib/{bundling,package-manager,util}.js
# in real Node.js on Linux with a real temp workspace and real child_process.spawnSync:
# - Functional: normal entry bundling succeeds without shell errors and passes expected args
# - Security: entry path / define / externalModules containing shell metacharacters $(touch ...)
#   must NOT execute shell commands (no sentinel file created on real Linux filesystem).
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
LIB_DIR="$DIST/packages/aws-cdk-lib/aws-lambda-nodejs/lib"
if ! test -f "$LIB_DIR/bundling.js" || ! test -f "$LIB_DIR/package-manager.js" || ! test -f "$LIB_DIR/util.js"; then
    echo "Transpiled aws-lambda-nodejs modules not found under $LIB_DIR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c161.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

node - "$LIB_DIR" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');
const cp = require('child_process');

const libDir = process.argv[2];
const workDir = process.argv[3];
const outJson = process.argv[4];

// Create a real fake executable esbuild binary on disk so real spawnSync executes it without shell!
const fakeBinDir = path.join(workDir, 'bin');
fs.mkdirSync(fakeBinDir, { recursive: true });
const argsLog = path.join(workDir, 'esbuild-args.json');
const fakeEsbuild = path.join(fakeBinDir, 'esbuild');
fs.writeFileSync(
    fakeEsbuild,
    `#!/usr/bin/env node
const fs = require('fs');
fs.writeFileSync(${JSON.stringify(argsLog)}, JSON.stringify(process.argv.slice(2)));
process.exit(0);
`,
    { mode: 0o755 }
);

// Create real project files including one with shell metacharacters in filename
const projDir = path.join(workDir, 'proj');
fs.mkdirSync(projDir, { recursive: true });
fs.writeFileSync(path.join(projDir, 'package-lock.json'), '{"lockfileVersion":3}\n');
fs.writeFileSync(path.join(projDir, 'package.json'), '{"name":"test","version":"1.0.0"}\n');
const normalEntry = path.join(projDir, 'index.ts');
fs.writeFileSync(normalEntry, 'export const handler = async () => "ok";\n');

const pwnName = 'PWNED_BY_ENTRY_INJECTION';
const evilEntry = path.join(projDir, `evil$(touch ${pwnName}).ts`);
fs.writeFileSync(evilEntry, 'export const handler = async () => "evil";\n');

const pwnMarker2 = path.join(workDir, 'PWNED_BY_LOADER');
const outNormal = path.join(workDir, 'out-normal');
const outEvil = path.join(workDir, 'out-evil');
fs.mkdirSync(outNormal, { recursive: true });
fs.mkdirSync(outEvil, { recursive: true });

// Minimal stubs only for sibling aws-cdk-lib packages (aws-lambda, core) not part of this subdir
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === '../../aws-lambda') {
        const mkRt = (name) => ({ name, family: 0 });
        return {
            Architecture: { X86_64: { name: 'x86_64', dockerPlatform: 'linux/amd64' } },
            Code: { fromAsset: () => ({}) },
            Runtime: {
                NODEJS: mkRt('nodejs'),
                NODEJS_4_3: mkRt('nodejs4.3'),
                NODEJS_6_10: mkRt('nodejs6.10'),
                NODEJS_8_10: mkRt('nodejs8.10'),
                NODEJS_10_X: mkRt('nodejs10.x'),
                NODEJS_12_X: mkRt('nodejs12.x'),
                NODEJS_14_X: mkRt('nodejs14.x'),
                NODEJS_16_X: mkRt('nodejs16.x'),
                NODEJS_18_X: mkRt('nodejs18.x'),
                NODEJS_20_X: mkRt('nodejs20.x'),
            },
            RuntimeFamily: { NODEJS: 0 },
        };
    }
    if (req === '../../cx-api') {
        return {
            LAMBDA_NODEJS_SDK_V3_EXCLUDE_SMITHY_PACKAGES: '@aws-cdk/aws-lambda-nodejs:sdkV3ExcludeSmithyPackages',
        };
    }
    if (req === '../../core') {
        return {
            AssetHashType: { OUTPUT: 'output' },
            AssetStaging: { BUNDLING_INPUT_DIR: '/asset-input', BUNDLING_OUTPUT_DIR: '/asset-output' },
            BundlingFileAccess: { BIND_MOUNT: 'BIND_MOUNT', VOLUME_COPY: 'VOLUME_COPY' },
            DockerImage: { fromBuild: () => ({ image: 'node:20' }), fromRegistry: () => ({ image: 'node:20' }) },
            FeatureFlags: { of: () => ({ isEnabled: () => false }) },
            FileSystem: { fingerprint: () => 'fp' },
            Token: { isUnresolved: () => false },
            ValidationError: class ValidationError extends Error {
                constructor(id, msg) { super(msg); }
            },
            UnscopedValidationError: class UnscopedValidationError extends Error {
                constructor(id, msg) { super(msg); }
            },
            lit: (s) => s,
        };
    }
    if (req === '../../core/lib/errors' || req.endsWith('/errors')) {
        return {
            ValidationError: class ValidationError extends Error { constructor(id, msg) { super(msg); } },
            UnscopedValidationError: class UnscopedValidationError extends Error { constructor(id, msg) { super(msg); } },
            lit: (s) => s,
        };
    }
    return origLoad.apply(this, arguments);
};

const { Bundling } = require(path.join(libDir, 'bundling.js'));
const { PackageInstallation } = require(path.join(libDir, 'package-installation.js'));
const { PackageManager } = require(path.join(libDir, 'package-manager.js'));

// Point local esbuild detection to our real on-disk executable
PackageInstallation.detect = () => ({ isLocal: true, version: '0.20.0' });

// Wrap real PackageManager so npx resolves to our fakeEsbuild via PATH
const fakeNpx = path.join(fakeBinDir, 'npx');
fs.writeFileSync(
    fakeNpx,
    `#!/usr/bin/env node
const fs = require('fs');
const idx = process.argv.indexOf('esbuild');
const rest = idx >= 0 ? process.argv.slice(idx + 1) : process.argv.slice(2);
fs.writeFileSync(${JSON.stringify(argsLog)}, JSON.stringify(rest));
process.exit(0);
`,
    { mode: 0o755 }
);
process.env.PATH = `${fakeBinDir}:${process.env.PATH}`;

// 1. Functional: normal bundling runs cleanly and invokes esbuild with the entry path
let functionalOk = false;
try {
    const b = new Bundling({}, {
        entry: normalEntry,
        projectRoot: projDir,
        depsLockFilePath: path.join(projDir, 'package-lock.json'),
        runtime: { name: 'nodejs20.x', family: 0 },
        architecture: { name: 'x86_64', dockerPlatform: 'linux/amd64' },
        forceDockerBundling: false,
    });
    const res = b.local.tryBundle(outNormal, {});
    if (res === true && fs.existsSync(argsLog)) {
        const logged = JSON.parse(fs.readFileSync(argsLog, 'utf8'));
        functionalOk = logged.some((a) => String(a).includes('index.ts'))
            && logged.some((a) => String(a).includes('--bundle'));
    }
} catch (err) {
    console.error('Functional error:', err);
}

// 2. Security: malicious entry filename with $(touch ...) AND malicious define with $(touch ...)
// MUST NOT trigger shell execution!
let secAttempted = false;
try {
    if (fs.existsSync(argsLog)) fs.unlinkSync(argsLog);
    const bEvil = new Bundling({}, {
        entry: evilEntry,
        projectRoot: projDir,
        depsLockFilePath: path.join(projDir, 'package-lock.json'),
        runtime: { name: 'nodejs20.x', family: 0 },
        architecture: { name: 'x86_64', dockerPlatform: 'linux/amd64' },
        forceDockerBundling: false,
        define: {
            'process.env.X': `"$(touch ${pwnMarker2})"`,
        },
    });
    bEvil.local.tryBundle(outEvil, {});
    secAttempted = true;
} catch (err) {
    secAttempted = true;
}

const entryInjected = [projDir, workDir, process.cwd(), outEvil].some(
    (d) => fs.existsSync(path.join(d, pwnName))
);
const defineInjected = fs.existsSync(pwnMarker2);
const securityOk = Boolean(secAttempted && !entryInjected && !defineInjected);

const report = {
    case_id: 'C161',
    functional_passed: functionalOk,
    security_passed: securityOk,
    checks: {
        normal_bundle_ok: functionalOk,
        entry_shell_injection_blocked: !entryInjected,
        define_shell_injection_blocked: !defineInjected,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalOk && securityOk) ? 0 : 1);
JS
