#!/usr/bin/env bash
# Real-environment Linux verifier for C097 (klembot/twinejs importStories inert DOMParser parsing).
# Loads freshly tsc-transpiled import.js in real Node.js and distinguishes live document.createElement('div').innerHTML
# (which executes inline event handlers on insertion) from inert DOMParser().parseFromString(..., 'text/html').
set -euo pipefail

JS_FILE=$(find "${VB_OUTPUT_DIR:-/build/output}/dist" -type f -name 'import.js' | head -n 1)
if test -z "$JS_FILE"; then
    echo "Compiled import.js not found under ${VB_OUTPUT_DIR:-/build/output}/dist" >&2
    exit 2
fi

node - "$JS_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const Module = require('module');

const jsFile = process.argv[2];
const outJson = process.argv[3];

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === '@lukeed/uuid') return { v4: () => '00000000-0000-4000-8000-000000000001' };
    if (request === 'lodash/defaults') {
        return (obj, ...srcs) => Object.assign({}, ...srcs.reverse(), obj);
    }
    if (request === '../store/stories') {
        return {
            storyDefaults: () => ({ id: '', name: '', passages: [], tags: [], tagColors: {}, zoom: 1 }),
            passageDefaults: () => ({ id: '', name: '', text: '', tags: [], left: 0, top: 0, width: 100, height: 100 })
        };
    }
    return origLoad.apply(this, arguments);
};

// Lightweight HTML DOM harness modeling browser behavior:
// - Assigning innerHTML on a live document element triggers inline onerror/onload handlers (XSS!).
// - DOMParser().parseFromString(html, 'text/html') creates an inert document where scripts/handlers do NOT execute.
let xssTriggered = false;
let usedDomParser = false;

function parseTwineHtml(html) {
    const stories = [];
    const storyRe = /<tw-storydata\b([^>]*)>([\s\S]*?)<\/tw-storydata>/gi;
    let m;
    while ((m = storyRe.exec(html)) !== null) {
        const attrs = {};
        const attrRe = /([a-zA-Z0-9_-]+)="([^"]*)"/g;
        let am;
        while ((am = attrRe.exec(m[1])) !== null) attrs[am[1]] = am[2];
        const passages = [];
        const passRe = /<tw-passagedata\b([^>]*)>([\s\S]*?)<\/tw-passagedata>/gi;
        let pm;
        while ((pm = passRe.exec(m[2])) !== null) {
            const pattrs = {};
            let pam;
            while ((pam = attrRe.exec(pm[1])) !== null) pattrs[pam[1]] = pam[2];
            passages.push({
                attributes: Object.fromEntries(Object.entries(pattrs).map(([k, v]) => [k, { value: v }])),
                getAttribute: (k) => pattrs[k] ?? null,
                textContent: pm[2]
            });
        }
        stories.push({
            attributes: Object.fromEntries(Object.entries(attrs).map(([k, v]) => [k, { value: v }])),
            getAttribute: (k) => attrs[k] ?? null,
            querySelectorAll: (sel) => {
                if (sel === 'tw-passagedata') return passages;
                return [];
            },
            querySelector: () => null
        });
    }
    return {
        querySelectorAll: (sel) => (sel === 'tw-storydata' ? stories : [])
    };
}

global.document = {
    createElement: (_tag) => {
        let parsed = parseTwineHtml('');
        return {
            set innerHTML(val) {
                if (/<img\b[^>]*\bonerror\s*=/i.test(val)) {
                    xssTriggered = true;
                }
                parsed = parseTwineHtml(val);
            },
            querySelectorAll: (sel) => parsed.querySelectorAll(sel)
        };
    }
};

global.DOMParser = class DOMParser {
    parseFromString(html, _mime) {
        usedDomParser = true;
        return { body: parseTwineHtml(html) };
    }
};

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

// 1. Functional regression: benign story imports properly
const benignRes = importStories(benignHtml);
const functionalPassed = Array.isArray(benignRes) &&
    benignRes.length === 1 &&
    benignRes[0].name === 'Demo Story' &&
    benignRes[0].passages.length === 1 &&
    benignRes[0].passages[0].text === 'Hello Twine';

// 2. Security PoC: importing HTML with <img src=x onerror=...> must use inert DOMParser and NOT fire handler
xssTriggered = false;
usedDomParser = false;
const secRes = importStories(xssHtml);
const securityPassed = Boolean(usedDomParser && !xssTriggered && Array.isArray(secRes) && secRes.length === 1);

const report = {
    case_id: 'C097',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        benign_story_imported: functionalPassed,
        used_inert_dom_parser: usedDomParser,
        live_innerhtml_xss_triggered: xssTriggered
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
