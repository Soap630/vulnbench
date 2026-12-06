#!/usr/bin/env bash
# Real-environment Linux verifier for C144 (lobehub/lobe-chat CVE-2025-59417).
# Executes real DOMPurify + jsdom against packages/utils/src/client/sanitize.ts (when present)
# and verifies SVG.tsx wires sanitizeSVGContent before dangerouslySetInnerHTML.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
export NODE_PATH="/build/deps/node_modules${NODE_PATH:+:$NODE_PATH}"

if test -f "$SRC/packages/utils/src/client/sanitize.ts"; then
    node - /build/tsc-pkg/package/lib/typescript.js "$SRC/packages/utils/src/client/sanitize.ts" "$DIST/packages/utils/src/client/sanitize.js" <<'JS'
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

node - "$SRC" "$DIST" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const { JSDOM } = require('jsdom');
const createDOMPurify = require('dompurify');
const Module = require('module');

const srcDir = process.argv[2];
const distDir = process.argv[3];
const outJson = process.argv[4];

// Bind real jsdom window + DOMPurify instance for Node execution
const jsdomWin = new JSDOM('').window;
const realDOMPurify = createDOMPurify(jsdomWin);
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === 'dompurify') {
        return Object.assign(realDOMPurify, { default: realDOMPurify, __esModule: true });
    }
    return origLoad.apply(this, arguments);
};

const svgTsxPath = path.join(srcDir, 'src/features/Portal/Artifacts/Body/Renderer/SVG.tsx');
const svgTsx = fs.readFileSync(svgTsxPath, 'utf8');

// Check how SVG.tsx renders content (on base it passes raw `content` to dangerouslySetInnerHTML;
// on patched it imports & calls `sanitizeSVGContent(content)`).
const sanitizeJs = path.join(distDir, 'packages/utils/src/client/sanitize.js');
let sanitizeFn = null;
if (fs.existsSync(sanitizeJs)) {
    const mod = require(sanitizeJs);
    sanitizeFn = mod.sanitizeSVGContent || (mod.default && mod.default.sanitizeSVGContent);
}

const wiredInSvgTsx = Boolean(
    sanitizeFn
    && /sanitizeSVGContent\s*\(\s*content\s*\)/.test(svgTsx)
    && !/dangerouslySetInnerHTML=\{\{\s*__html:\s*content\s*\}\}/.test(svgTsx)
);

// Effective rendering pipeline matching SVG.tsx
const renderSvg = (content) => (wiredInSvgTsx ? sanitizeFn(content) : content);

const safeSvg = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><circle cx="50" cy="50" r="40" fill="red" /></svg>';
const outSafe = renderSvg(safeSvg);
const functionalPassed = outSafe.includes('<svg') && outSafe.includes('<circle') && outSafe.includes('fill="red"');

const xssScript = '<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script><circle cx="10" cy="10" r="5" /></svg>';
const xssEvent = '<svg xmlns="http://www.w3.org/2000/svg"><circle cx="10" cy="10" r="5" onload="alert(1)" onclick="evil()" /></svg>';
const outScript = renderSvg(xssScript);
const outEvent = renderSvg(xssEvent);
const scriptRemoved = !outScript.toLowerCase().includes('<script') && !outScript.includes('alert(1)');
const eventRemoved = !outEvent.toLowerCase().includes('onload') && !outEvent.toLowerCase().includes('onclick');
const securityPassed = Boolean(wiredInSvgTsx && scriptRemoved && eventRemoved);

const report = {
    case_id: 'C144',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        safe_svg_preserved: functionalPassed,
        sanitize_wired_in_svg_tsx: wiredInSvgTsx,
        script_tag_removed: scriptRemoved,
        event_handlers_removed: eventRemoved,
    },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
