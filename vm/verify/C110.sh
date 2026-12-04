#!/usr/bin/env bash
# Real-environment Linux verifier for C110 (super-productivity removal of dangerous EXEC IPC bridge).
# Loads freshly tsc-transpiled electron/preload.js, electron/ipc-handler.js, and ipc-events.const.js in Node.js.
set -euo pipefail

DIST_DIR="${VB_OUTPUT_DIR:-/build/output}/dist"
PRELOAD_JS="$DIST_DIR/electron/preload.js"
HANDLER_JS="$DIST_DIR/electron/ipc-handler.js"
EVENTS_JS="$DIST_DIR/electron/shared-with-frontend/ipc-events.const.js"

if ! test -f "$PRELOAD_JS" || ! test -f "$HANDLER_JS" || ! test -f "$EVENTS_JS"; then
    echo "Compiled electron JS files missing in $DIST_DIR" >&2
    exit 2
fi

node - "$PRELOAD_JS" "$HANDLER_JS" "$EVENTS_JS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');

const preloadJs = process.argv[2];
const handlerJs = process.argv[3];
const eventsJs = process.argv[4];
const outJson = process.argv[5];

let exposedApi = null;
const sentMessages = [];
let execIpcInitialized = false;
let shortcutsIpcInitialized = false;
let clipboardIpcInitialized = false;

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') {
        return {
            ipcRenderer: {
                send: (ch, ...args) => sentMessages.push([ch, args]),
                invoke: async () => null,
                on: () => {},
                removeListener: () => {}
            },
            webFrame: { setZoomFactor: () => {}, getZoomFactor: () => 1 },
            contextBridge: {
                exposeInMainWorld: (name, api) => {
                    if (name === 'ea') exposedApi = api;
                }
            },
            webUtils: { getPathForFile: () => '' }
        };
    }
    if (request === 'electron-log/main') return { log: () => {} };
    if (request === './common.const') return { IS_GNOME_DESKTOP: false, IS_GNOME_WAYLAND: false };
    if (request === './shared-with-frontend/get-dist-channel') return { getDistChannel: () => 'prod' };
    if (request === './plugin-node-executor') return { pluginNodeExecutor: {} };
    if (request === './clipboard-image-handler') return { initClipboardImageHandlers: () => { clipboardIpcInitialized = true; } };
    if (request === './local-rest-api') return { initLocalRestApi: () => {} };
    if (request === './ipc-handlers') {
        return {
            initAppControlIpc: () => {},
            initAppDataIpc: () => {},
            initExecIpc: () => { execIpcInitialized = true; },
            initGlobalShortcutsIpc: () => { shortcutsIpcInitialized = true; },
            initJiraIpc: () => {},
            initSystemIpc: () => {}
        };
    }
    return origLoad.apply(this, arguments);
};

// 1. Load compiled IPC enum
const { IPC } = require(eventsJs);
const normalEventsPresent = IPC.BACKUP === 'BACKUP' && IPC.TRANSFER_SETTINGS_TO_ELECTRON === 'TRANSFER_SETTINGS_TO_ELECTRON';
const execEventRemoved = !('EXEC' in IPC);

// 2. Load compiled preload.js and inspect exposed ElectronAPI
require(preloadJs);
const preloadFunctional = Boolean(
    exposedApi && typeof exposedApi.updateTodayTasks === 'function'
);
if (preloadFunctional) {
    exposedApi.updateTodayTasks([{ id: 't1' }]);
}
const normalIpcSent = sentMessages.some(([ch]) => ch === 'TODAY_TASKS_UPDATED');
const preloadExecRemoved = Boolean(exposedApi && typeof exposedApi.exec === 'undefined');

// 3. Load compiled ipc-handler.js and execute initIpcInterfaces()
const { initIpcInterfaces } = require(handlerJs);
initIpcInterfaces();
const handlerFunctional = shortcutsIpcInitialized && clipboardIpcInitialized;
const handlerExecRemoved = !execIpcInitialized;

const functionalPassed = Boolean(normalEventsPresent && preloadFunctional && normalIpcSent && handlerFunctional);
const securityPassed = Boolean(execEventRemoved && preloadExecRemoved && handlerExecRemoved);

const report = {
    case_id: 'C110',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        normal_events_present: normalEventsPresent,
        preload_update_tasks_ok: preloadFunctional && normalIpcSent,
        handler_normal_inits_ok: handlerFunctional,
        ipc_exec_enum_removed: execEventRemoved,
        preload_exec_removed: preloadExecRemoved,
        handler_init_exec_removed: handlerExecRemoved
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
