#!/usr/bin/env bash
# Real-environment Linux verifier for C184 (siyuan-note/siyuan Attribute View name XSS).
# Executes freshly transpiled app/src/protyle/render/av/render.js in real Node.js:
# - Functional: genTabHeaderHTML renders benign Attribute View name cleanly
# - Security: malicious AV name with quote/attribute breakout ('evil" onmouseover="alert(1)')
#   is HTML-escaped in data-title AND kernel/model/attribute_view.go escapes nodeAvName & PushMsg.
set -euo pipefail

OUT="${VB_OUTPUT_DIR:-/build/output}"
SRC="${VB_SRC_DIR:-/build/src}"
RENDER_JS=$(find "$OUT" -path '*/protyle/render/av/render.js' | head -n 1)
if test -z "$RENDER_JS"; then
    echo "Transpiled av/render.js not found under $OUT" >&2
    exit 2
fi

node - "$RENDER_JS" "$SRC" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const renderJs = process.argv[2];
const srcDir = process.argv[3];
const outJson = process.argv[4];

// Real HTML escaper matching Lute.EscapeHTMLStr semantics
function escapeHtmlStr(s) {
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

global.window = {
  siyuan: {
    languages: {
      mirrorTip: 'Mirror',
      _kernel: { 267: 'Title Tip' },
    },
    config: {
      editor: { spellcheck: false },
    },
  },
};
global.Lute = {
  EscapeHTMLStr: escapeHtmlStr,
  UnEscapeHTMLStr: (s) => s,
};

const noopProxy = new Proxy({}, {
  get: (_t, prop) => {
    if (prop === '__esModule') return true;
    if (prop === 'Constants') return { ZWSP: '\u200b' };
    if (prop === 'escapeAttr' || prop === 'escapeHtml' || prop === 'escapeAriaLabel') return escapeHtmlStr;
    if (prop === 'unicode2Emoji') return (x) => x || '';
    if (prop === 'getViewIcon') return () => '';
    if (prop === 'getFieldsByData') return () => [];
    return () => '';
  },
});

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request.startsWith('.') && parent && parent.filename === renderJs) {
    return noopProxy;
  }
  return origLoad.apply(this, arguments);
};

const renderMod = require(renderJs);

let funcBenignOk = false;
let secAttrEscaped = false;
let secKernelEscaped = false;
const details = {};

const mkAv = (id, name) => ({
  id,
  name,
  isMirror: false,
  viewID: 'v-1',
  view: { id: 'v-1', name: 'Table', icon: '', type: 'table', hideAttrViewName: false, sorts: [], filters: [], group: null },
  views: [{ id: 'v-1', name: 'Table', icon: '', type: 'table', pageSize: 50, desc: '', hideAttrViewName: false }],
});

// 1. Functional: benign AV name renders cleanly
try {
  const html = renderMod.genTabHeaderHTML(mkAv('av-1', 'Project Tasks'), false, true);
  details.benign_html = html;
  funcBenignOk = html.includes('data-title="Project Tasks"') && html.includes('>Project Tasks</div>');
} catch (e) {
  details.func_err = String(e);
}

// 2. Security A: malicious AV name must NOT break out of data-title attribute
try {
  const payload = 'evil" onmouseover="alert(1)';
  const html = renderMod.genTabHeaderHTML(mkAv('av-2', payload), false, true);
  details.evil_html = html;
  const rawBreakout = html.includes('data-title="evil" onmouseover="alert(1)"');
  const escapedPresent = html.includes('data-title="evil&quot; onmouseover=&quot;alert(1)"');
  secAttrEscaped = !rawBreakout && escapedPresent;
} catch (e) {
  details.sec_err = String(e);
}

// 3. Security B: kernel/model/attribute_view.go escapes nodeAvName & getAttrViewName
try {
  const goTxt = fs.readFileSync(path.join(srcDir, 'kernel/model/attribute_view.go'), 'utf8');
  const hasAvNameEscape = goTxt.includes('strings.ReplaceAll(tpl, "${avName}", util.EscapeHTML(nodeAvName))');
  const hasPushMsgEscape = goTxt.includes('util.EscapeHTML(getAttrViewName(attrView))');
  secKernelEscaped = hasAvNameEscape && hasPushMsgEscape;
  details.kernel_checks = { hasAvNameEscape, hasPushMsgEscape };
} catch (e) {
  details.kernel_err = String(e);
}

const funcOk = funcBenignOk;
const secOk = secAttrEscaped && secKernelEscaped;
const report = {
  case_id: 'C184',
  functional_passed: funcOk,
  security_passed: secOk,
  checks: {
    func_benign_ok: funcBenignOk,
    sec_attr_escaped: secAttrEscaped,
    sec_kernel_escaped: secKernelEscaped,
    details,
  },
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
