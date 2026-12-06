#!/usr/bin/env bash
# Real-environment Linux verifier for C154 (vitest-dev/vitest CVE-2026-47429).
# Loads freshly transpiled resolveConfig.js and api/setup.js with real birpc + ws + flatted + tinyrainbow,
# tests resolveApiServerConfig defaults on 0.0.0.0 vs localhost, and exercises saveTestFile RPC on real /tmp files.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
SETUP_JS="$DIST/packages/vitest/src/api/setup.js"
CFG_JS="$DIST/packages/vitest/src/node/config/resolveConfig.js"
if ! test -f "$SETUP_JS" || ! test -f "$CFG_JS"; then
    echo "Transpiled vitest files missing under $DIST" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c154.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
export NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}"

node - "$SETUP_JS" "$CFG_JS" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');
const EventEmitter = require('events');

const setupJs = process.argv[2];
const cfgJs = process.argv[3];
const workDir = process.argv[4];
const outJson = process.argv[5];

let capturedRpcHandlers = null;
const realBirpc = require('birpc');
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'birpc') {
        return {
            ...realBirpc,
            createBirpc(handlers, opts) {
                capturedRpcHandlers = handlers;
                return realBirpc.createBirpc(handlers, opts);
            },
        };
    }
    if (req === '@vitest/utils/helpers') {
        return { noop: () => {}, slash: (s) => s.replace(/\\/g, '/'), toArray: (v) => (v == null ? [] : Array.isArray(v) ? v : [v]) };
    }
    if (req === 'local-pkg') return { resolveModule: () => null };
    if (req === 'pathe') return { normalize: path.posix.normalize, relative: path.posix.relative, resolve: path.resolve };
    if (req === 'vite') return { mergeConfig: (a, b) => ({ ...a, ...b }) };
    if (req.endsWith('/constants') || req === '../constants' || req === '../../constants') {
        return { API_PATH: '/__vitest_api__', configFiles: [], defaultBrowserPort: 63315, defaultInspectPort: 9229, defaultPort: 51204 };
    }
    if (req.endsWith('/defaults') || req === '../../defaults') {
        return { benchmarkConfigDefaults: {}, configDefaults: {} };
    }
    if (req.endsWith('/vite') || req === '../node/vite') {
        return { isFileServingAllowed: () => true };
    }
    if (req.endsWith('/check') || req === './check') {
        return { isValidApiRequest: () => true };
    }
    if (req.includes('utils/') || req.includes('sequencers/')) {
        return new Proxy({}, { get: () => () => ({}) });
    }
    return origLoad.apply(this, arguments);
};

const { resolveApiServerConfig } = require(cfgJs);
const { setup } = require(setupJs);

async function testSetupWithConfig(apiCfg, filePath, newContent) {
    capturedRpcHandlers = null;
    const httpServer = new EventEmitter();
    let rerunCalled = false;
    const fakeCtx = {
        config: { api: apiCfg },
        vite: { config: { server: {} }, httpServer },
        state: {
            getFiles: () => [],
            idMap: new Map([[filePath, { filepath: filePath }]]),
        },
        rerunFiles: async () => { rerunCalled = true; },
        rerunTask: async () => { rerunCalled = true; },
        updateSnapshot: async () => { rerunCalled = true; },
        logger: { error: () => {} },
        _testRun: { updated: async () => {} },
    };
    setup(fakeCtx, { httpServer });
    // Trigger ws connection handler directly via WebSocketServer emit
    // Actually setup attaches `httpServer.on('upgrade', ...)` -> wait, let's check how setupClient is triggered!
    // Emit a fake WebSocket on the wss or call upgrade with a mock socket? Easier: intercept WebSocketServer!
    return { fakeCtx, rerunCalled };
}

// Intercept WebSocketServer so httpServer 'upgrade' triggers setupClient(fakeWs)
const realWs = require('ws');
let lastWss = null;
Module._load = (function (prev) {
    return function (req, parent, isMain) {
        if (req === 'ws') {
            return {
                ...realWs,
                WebSocketServer: class extends realWs.WebSocketServer {
                    constructor(opts) {
                        super(opts);
                        lastWss = this;
                    }
                    handleUpgrade(_req, _sock, _head, cb) {
                        const fakeWs = new EventEmitter();
                        fakeWs.send = () => {};
                        fakeWs.close = () => {};
                        cb(fakeWs);
                    }
                },
            };
        }
        return prev.apply(this, arguments);
    };
})(Module._load);

// Reload setup.js with wrapped WebSocketServer
delete require.cache[require.resolve(setupJs)];
const { setup: setupWrapped } = require(setupJs);

async function runRpcScenario(apiCfg, filePath, contentToWrite) {
    capturedRpcHandlers = null;
    lastWss = null;
    let rerunCalled = false;
    const httpServer = new EventEmitter();
    const fakeCtx = {
        config: { api: apiCfg },
        vite: { config: { server: {} }, httpServer },
        reporters: [],
        state: {
            getFiles: () => [],
            idMap: new Map([[filePath, { filepath: filePath }]]),
            filesMap: new Map([[filePath, [{ filepath: filePath }]]]),
        },
        projects: [{ config: { root: workDir } }],
        rerunFiles: async () => { rerunCalled = true; },
        rerunTask: async () => { rerunCalled = true; },
        updateSnapshot: async () => { rerunCalled = true; },
        logger: { error: () => {} },
        _testRun: { updated: async () => {} },
    };
    setupWrapped(fakeCtx, { httpServer });
    httpServer.emit(
        'upgrade',
        { url: '/__vitest_api__', headers: {} },
        { destroy: () => {} },
        Buffer.alloc(0),
    );
    if (!capturedRpcHandlers) throw new Error('RPC handlers not initialized');
    await capturedRpcHandlers.saveTestFile(filePath, contentToWrite);
    await capturedRpcHandlers.rerun([filePath]);
    return { fileAfter: fs.readFileSync(filePath, 'utf8'), rerunCalled };
}

async function main() {
    // 1. Functional: localhost config allows write & exec, and saveTestFile writes real file
    const localApi = resolveApiServerConfig({ api: { host: 'localhost', port: 51204 } }, 51204);
    const localFile = path.join(workDir, 'local.test.js');
    fs.writeFileSync(localFile, 'original', 'utf8');
    const resLocal = await runRpcScenario(localApi, localFile, 'updated-local');
    const functionalPassed = (resLocal.fileAfter === 'updated-local') && resLocal.rerunCalled;

    // 2. Security: network-exposed host (0.0.0.0) must default allowWrite=false & allowExec=false
    //    AND saveTestFile / rerun must be blocked!
    const remoteApi = resolveApiServerConfig({ api: { host: '0.0.0.0', port: 51204 } }, 51204);
    const remoteFile = path.join(workDir, 'remote.test.js');
    fs.writeFileSync(remoteFile, 'original-remote', 'utf8');
    const resRemote = await runRpcScenario(remoteApi, remoteFile, 'PWNED');
    const remoteDefaultsSafe = (remoteApi && remoteApi.allowWrite === false && remoteApi.allowExec === false);
    const remoteWriteBlocked = (resRemote.fileAfter === 'original-remote');
    const remoteExecBlocked = !resRemote.rerunCalled;
    const securityPassed = Boolean(remoteDefaultsSafe && remoteWriteBlocked && remoteExecBlocked);

    const report = {
        case_id: 'C154',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            local_save_and_rerun_ok: functionalPassed,
            remote_defaults_safe: remoteDefaultsSafe,
            remote_write_blocked: remoteWriteBlocked,
            remote_exec_blocked: remoteExecBlocked,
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
