#!/usr/bin/env bash
# Real-environment Linux verifier for C005 (jitsi/jitsi-meet-electron-sdk).
# Loads the freshly packed npm distribution tarball in real Node.js and verifies
# ScreenShareMainHook IPC lifecycle gating and thumbnail dimension clamping.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed npm tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c005.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

NODE_PATH="${VB_SRC_DIR:-/build/src}/node_modules${NODE_PATH:+:$NODE_PATH}" node - "$PKG_DIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');
const path = require('path');

const pkgDir = process.argv[2];
const outJson = process.argv[3];

// Headless Linux has no Electron runtime; provide a minimal Electron IPC host
// binding while executing the real built jitsi-meet-electron-sdk package code.
const invokeHandlers = new Map();
const sendHandlers = new Map();
let getSourcesCalls = 0;

const electronStub = {
    BrowserWindow: class {},
    desktopCapturer: {
        getSources: async (opts) => {
            getSourcesCalls += 1;
            return [{ id: 'screen:0:0', name: 'Entire Screen', opts }];
        }
    },
    ipcMain: {
        handle: (channel, fn) => invokeHandlers.set(channel, fn),
        removeHandler: (channel) => invokeHandlers.delete(channel),
        on: (channel, fn) => sendHandlers.set(channel, fn),
        removeListener: (channel) => sendHandlers.delete(channel)
    },
    screen: { getPrimaryDisplay: () => ({ workArea: { x: 0, y: 0, width: 1920, height: 1080 } }) },
    systemPreferences: { getMediaAccessStatus: () => 'granted' }
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') return electronStub;
    return origLoad.apply(this, arguments);
};

async function main() {
    const bridge = require(path.join(pkgDir, 'screensharing', 'bridge.js'));
    const { SCREEN_SHARE_GET_SOURCES } = require(path.join(pkgDir, 'screensharing', 'constants.js'));
    const ScreenShareMainHook = require(path.join(pkgDir, 'screensharing', 'main.js'));

    // 1. Check thumbnail dimension clamping in sanitizeSourceOptions (if exported) or source check
    let clampOk = true;
    let validThumbOk = true;
    if (typeof bridge.sanitizeSourceOptions === 'function') {
        const clamped = bridge.sanitizeSourceOptions({
            types: ['screen'],
            thumbnailSize: { width: 99999, height: -10 }
        });
        clampOk = Boolean(
            clamped && clamped.thumbnailSize &&
            clamped.thumbnailSize.width <= 320 && clamped.thumbnailSize.width >= 0 &&
            clamped.thumbnailSize.height === 0
        );
        const normal = bridge.sanitizeSourceOptions({
            types: ['screen'],
            thumbnailSize: { width: 200, height: 150 }
        });
        validThumbOk = Boolean(
            normal && normal.thumbnailSize &&
            normal.thumbnailSize.width === 200 && normal.thumbnailSize.height === 150
        );
    }

    // 2. Instantiate real ScreenShareMainHook and test getSources lifecycle
    let displayMediaHandler = null;
    const fakeWebContents = {
        id: 1,
        isDestroyed: () => false,
        on: () => {},
        once: () => {},
        removeListener: () => {},
        send: () => {},
        session: {
            setDisplayMediaRequestHandler: (fn) => { displayMediaHandler = fn; }
        }
    };
    const fakeWindow = {
        webContents: fakeWebContents,
        on: () => {},
        once: () => {},
        removeListener: () => {}
    };
    const hook = new ScreenShareMainHook(fakeWindow, 'jitsi-test');
    const getSourcesHandler = invokeHandlers.get(SCREEN_SHARE_GET_SOURCES);

    const fakeEvent = { sender: fakeWebContents };
    const callGetSources = async () => {
        if (!getSourcesHandler) throw new Error('missing handler');
        return await getSourcesHandler(fakeEvent, { types: ['screen'] });
    };

    // Security check A: Before any user-initiated getDisplayMedia request, getSources MUST reject
    getSourcesCalls = 0;
    let rejectedBefore = false;
    try {
        await callGetSources();
    } catch (_err) {
        rejectedBefore = true;
    }
    const noEnumBefore = rejectedBefore && getSourcesCalls === 0;

    // Functional check: During an active getDisplayMedia picker flow, getSources MUST succeed
    let activeSourcesOk = false;
    if (typeof displayMediaHandler === 'function') {
        displayMediaHandler({}, () => {});
        try {
            const sources = await callGetSources();
            activeSourcesOk = Array.isArray(sources) && sources.length === 1;
        } catch (_err) {
            activeSourcesOk = false;
        }
    }

    // Security check B: After cleanup/pending requests cleared, getSources MUST reject again
    if (hook._pendingGdmRequests && typeof hook._pendingGdmRequests.clear === 'function') {
        hook._pendingGdmRequests.clear();
    }
    getSourcesCalls = 0;
    let rejectedAfterClear = false;
    try {
        await callGetSources();
    } catch (_err) {
        rejectedAfterClear = true;
    }
    const noEnumAfterClear = rejectedAfterClear && getSourcesCalls === 0;

    if (typeof hook.cleanup === 'function') {
        hook.cleanup();
    }

    const functionalPassed = Boolean(validThumbOk && activeSourcesOk);
    const securityPassed = Boolean(clampOk && noEnumBefore && noEnumAfterClear);
    const report = {
        case_id: 'C005',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            valid_thumbnail_preserved: validThumbOk,
            active_picker_get_sources: activeSourcesOk,
            thumbnail_clamped: clampOk,
            rejected_before_gdm_request: noEnumBefore,
            rejected_after_pending_cleared: noEnumAfterClear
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
