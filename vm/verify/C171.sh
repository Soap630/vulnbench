#!/usr/bin/env bash
# Real-environment Linux verifier for C171 (siyuan-note/siyuan CVE-2026-40322 / GHSA-x63q-3rcj-hhp5).
# Executes freshly transpiled app/src/protyle/render/mermaidRender.js inside real JSDOM + real DOMPurify:
# - Functional: normal Mermaid SVG renders cleanly into renderElement.lastElementChild.innerHTML
# - Security: malicious Mermaid SVG containing href="javascript:alert(1)" or <script> / onerror
#   is sanitized via window.DOMPurify.sanitize before writing to innerHTML.
set -euo pipefail

JS_FILE="${VB_OUTPUT_DIR:-/build/output}/dist/app/src/protyle/render/mermaidRender.js"
if ! test -f "$JS_FILE"; then
    echo "Transpiled mermaidRender.js not found at $JS_FILE" >&2
    exit 2
fi

NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}" node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');
const { JSDOM } = require('jsdom');
const createDOMPurify = require('dompurify');

const jsFile = process.argv[2];
const outJson = process.argv[3];

const dom = new JSDOM('<!doctype html><html><body></body></html>');
const win = dom.window;
const doc = win.document;
const realDOMPurify = createDOMPurify(win);

const benignSvg = '<svg xmlns="http://www.w3.org/2000/svg"><g><rect width="40" height="20"></rect><text>Hello</text></g></svg>';
const evilSvg = '<svg xmlns="http://www.w3.org/2000/svg"><a href="javascript:alert(1)" xlink:href="javascript:alert(2)"><rect width="10" height="10" onclick="alert(3)"/></a><script>pwn()</script></svg>';

let domPurifyCalls = 0;
win.DOMPurify = {
    sanitize: (dirty, opts) => {
        domPurifyCalls += 1;
        return realDOMPurify.sanitize(dirty, opts);
    },
};
win.siyuan = { config: { appearance: { mode: 0 } } };
win.zenuml = {};
win.mermaid = {
    registerExternalDiagrams: async () => {},
    registerIconPacks: () => {},
    initialize: () => {},
    render: async (id, content) => ({
        svg: content.includes('EVIL') ? evilSvg : benignSvg,
    }),
};

global.window = win;
global.document = doc;
global.MutationObserver = win.MutationObserver;
global.Lute = {
    NewNodeID: () => '12345',
    UnEscapeHTMLStr: (s) => s,
};

const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === '../util/addScript') return { addScript: async () => {} };
    if (req === '../../constants') return { Constants: { PROTYLE_CDN: 'https://cdn.local', ZWSP: '\u200b' } };
    if (req === '../util/hasClosest') {
        return { hasClosestByAttribute: () => null, hasClosestByClassName: () => null };
    }
    if (req === './util') return { genIconHTML: () => '<div class="protyle-icons"></div>' };
    return origLoad.apply(this, arguments);
};

const { mermaidRender } = require(jsFile);

function makeBlock(content) {
    const el = doc.createElement('div');
    el.setAttribute('data-subtype', 'mermaid');
    el.setAttribute('data-content', content);
    const icons = doc.createElement('div');
    icons.className = 'protyle-icons';
    Object.defineProperty(icons, 'clientWidth', { value: 100 });
    const renderDiv = doc.createElement('div');
    el.appendChild(icons);
    el.appendChild(renderDiv);
    doc.body.appendChild(el);
    return { el, renderDiv };
}

async function main() {
    const benign = makeBlock('graph TD; A-->B;');
    const evil = makeBlock('EVIL_DIAGRAM');

    mermaidRender(benign.el);
    mermaidRender(evil.el);

    // Wait for async addScript().then(...).then(async () => initMermaid) microtasks
    await new Promise((r) => setTimeout(r, 80));

    const benignHtml = benign.renderDiv.lastElementChild ? benign.renderDiv.lastElementChild.innerHTML : '';
    const evilHtml = evil.renderDiv.lastElementChild ? evil.renderDiv.lastElementChild.innerHTML : '';

    const funcBenignRendered = benignHtml.includes('<svg') && benignHtml.includes('Hello');
    const secNoJsHref = !evilHtml.toLowerCase().includes('javascript:');
    const secNoScript = !evilHtml.toLowerCase().includes('<script');
    const secNoOnclick = !evilHtml.toLowerCase().includes('onclick=');
    const secSanitizerInvoked = domPurifyCalls > 0;

    const funcOk = Boolean(funcBenignRendered);
    const secOk = Boolean(secSanitizerInvoked && secNoJsHref && secNoScript && secNoOnclick);

    const report = {
        case_id: 'C171',
        functional_passed: funcOk,
        security_passed: secOk,
        checks: {
            func_benign_svg_rendered: funcBenignRendered,
            sec_dompurify_invoked: secSanitizerInvoked,
            sec_no_javascript_href: secNoJsHref,
            sec_no_script_tag: secNoScript,
            sec_no_onclick_attr: secNoOnclick,
        },
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((funcOk && secOk) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(1);
});
JS
