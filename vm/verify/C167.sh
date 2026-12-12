#!/usr/bin/env bash
# Real-environment Linux verifier for C167 (jupyterlab/jupyterlab-desktop CVE-2026-102530 / GHSA-vrj4-r4fw-9rfh).
# Runs freshly transpiled src/main/remoteserverselectdialog/remoteserverselectdialog.js with real `ejs` in Node.js:
# - Functional: normal recent remote server URLs render properly in the dialog HTML
# - Security: a malicious URL containing <img src=x onerror=alert(1)> or <script> is HTML-escaped
#   and does NOT appear as raw unescaped HTML tags in the rendered dialog.
set -euo pipefail

JS_FILE="${VB_OUTPUT_DIR:-/build/output}/dist/src/main/remoteserverselectdialog/remoteserverselectdialog.js"
if ! test -f "$JS_FILE"; then
    echo "Transpiled remoteserverselectdialog.js not found at $JS_FILE" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c167.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}" node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');

const jsFile = process.argv[2];
const outJson = process.argv[3];

let capturedHtml = '';
const benignUrl = 'https://lab.example.org:8888/lab';
const xssPayload = 'https://evil.test/?x=<img src=x onerror=alert(1)><script>pwn()</script>';

const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'electron') {
        return { BrowserWindow: class {} };
    }
    if (req === '../config/appdata') {
        return {
            appData: {
                recentRemoteURLs: [
                    { url: benignUrl },
                    { url: xssPayload },
                ],
            },
        };
    }
    if (req === '../dialog/themedwindow') {
        return {
            ThemedWindow: class {
                constructor() {}
                loadDialogContent(html) { capturedHtml = String(html || ''); }
                load() {}
                get window() { return { webContents: { send: () => {}, on: () => {} }, on: () => {} }; }
            },
        };
    }
    if (req === '../eventmanager') {
        return {
            EventManager: class {
                registerEventHandler() {}
                registerSyncEventHandler() {}
                unregisterEventHandler() {}
            },
        };
    }
    if (req === '../eventtypes') {
        return { EventTypeMain: {}, EventTypeRenderer: {} };
    }
    return origLoad.apply(this, arguments);
};

const { RemoteServerSelectDialog } = require(jsFile);

let constructed = false;
try {
    const dlg = new RemoteServerSelectDialog({
        isDarkTheme: false,
        parent: {},
        modal: true,
        persistSessionData: true,
        evm: { registerEventHandler: () => {}, registerSyncEventHandler: () => {} },
    });
    dlg.load();
    constructed = true;
} catch (err) {
    console.error('Constructor error:', err);
}

const funcBenignRendered = constructed && capturedHtml.includes(benignUrl) && capturedHtml.includes('<jp-menu-item');
const secNoRawImg = constructed && !capturedHtml.includes('<img src=x onerror=alert(1)>');
const secNoRawScript = constructed && !capturedHtml.includes('<script>pwn()</script>');
const secEscapedPresent = constructed && (capturedHtml.includes('&lt;img') || capturedHtml.includes('&#60;img'));

const funcOk = Boolean(funcBenignRendered);
const secOk = Boolean(secNoRawImg && secNoRawScript && secEscapedPresent);

const report = {
    case_id: 'C167',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
        constructed,
        func_benign_url_rendered: funcBenignRendered,
        sec_no_raw_img_tag: secNoRawImg,
        sec_no_raw_script_tag: secNoRawScript,
        sec_escaped_html_present: secEscapedPresent,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((funcOk && secOk) ? 0 : 1);
JS
