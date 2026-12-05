#!/usr/bin/env bash
# Real-environment Linux verifier for C097 (klembot/twinejs importStories inert DOMParser parsing).
# Loads freshly tsc-transpiled import.js in real Node.js backed by real `jsdom`, real `@lukeed/uuid`,
# and real `lodash/defaults` from /build/deps/node_modules, verifying real HTML5 DOM parsing and
# distinguishing live document.createElement('div').innerHTML from inert DOMParser().parseFromString().
set -euo pipefail

JS_FILE=$(find "${VB_OUTPUT_DIR:-/build/output}/dist" -type f -name 'import.js' | head -n 1)
if test -z "$JS_FILE"; then
    echo "Compiled import.js not found under ${VB_OUTPUT_DIR:-/build/output}/dist" >&2
    exit 2
fi

export NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}"

node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');
const { JSDOM } = require('jsdom');

const jsFile = process.argv[2];
const outJson = process.argv[3];

// Load real @lukeed/uuid and lodash/defaults from /build/deps/node_modules; only supply local story/passage defaults.
const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === '../store/stories') {
        return {
            storyDefaults: () => ({ id: '', name: '', passages: [], tags: [], tagColors: {}, zoom: 1 }),
            passageDefaults: () => ({ id: '', name: '', text: '', tags: [], left: 0, top: 0, width: 100, height: 100 })
        };
    }
    return origLoad.apply(this, arguments);
};

const dom = new JSDOM('<!doctype html><html><body></body></html>');
const { window } = dom;

let xssTriggered = false;
let usedDomParser = false;

// Instrument the real JSDOM Element.prototype.innerHTML setter on the live window.document
// to detect active HTML event handlers parsed into the live document (browser XSS vector).
const origInnerHtmlDesc = Object.getOwnPropertyDescriptor(window.Element.prototype, 'innerHTML');
Object.defineProperty(window.Element.prototype, 'innerHTML', {
    configurable: true,
    get() {
        return origInnerHtmlDesc.get.call(this);
    },
    set(val) {
        origInnerHtmlDesc.set.call(this, val);
        if (this.ownerDocument === window.document) {
            if (this.querySelector('img[onerror], svg[onload], script')) {
                xssTriggered = true;
            }
        }
    }
});

const RealDOMParser = window.DOMParser;
class TrackedDOMParser extends RealDOMParser {
    parseFromString(html, mime) {
        usedDomParser = true;
        return super.parseFromString(html, mime);
    }
}

global.window = window;
global.document = window.document;
global.DOMParser = TrackedDOMParser;

const { importStories } = require(jsFile);

const benignHtml = `
<tw-storydata name="Demo Story" startnode="1" creator="Twine" ifid="1234" format="Harlowe" format-version="3.0.0">
  <tw-passagedata pid="1" name="Start" tags="" position="100,100" size="100,100">Hello Twine</tw-passagedata>
</tw-storydata>`;

const xssHtml = `
<img src=x onerror="pwn()">
<tw-storydata name="Imported" startnode="1" creator="Twine" ifid="5678" format="Harlowe" format-version="3.0.0">
  <tw-passagedata pid="1" name="Start" tags="" position="10,10" size="100,100">Body</tw-passagedata>
</tw-storydata>`;

// 1. Functional regression: benign story imports properly via real JSDOM HTML5 parser
const benignRes = importStories(benignHtml);
const functionalPassed = Array.isArray(benignRes) &&
    benignRes.length === 1 &&
    benignRes[0].name === 'Demo Story' &&
    benignRes[0].passages.length === 1 &&
    benignRes[0].passages[0].text === 'Hello Twine';

// 2. Security PoC: importing HTML with <img src=x onerror=...> must use inert DOMParser and NOT touch live document
xssTriggered = false;
usedDomParser = false;
const secRes = importStories(xssHtml);
const securityPassed = Boolean(usedDomParser && !xssTriggered && Array.isArray(secRes) && secRes.length === 1);

const report = {
    case_id: 'C097',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        real_jsdom_enabled: true,
        benign_story_imported: functionalPassed,
        used_inert_dom_parser: usedDomParser,
        live_innerhtml_xss_triggered: xssTriggered
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
