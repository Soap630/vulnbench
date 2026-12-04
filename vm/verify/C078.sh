#!/usr/bin/env bash
# Real-environment Linux verifier for C078 (TriliumNext/Trilium search icon HTML escaping XSS).
# Loads freshly tsc-transpiled quick_search.mjs and note_autocomplete.mjs in real Node.js
# and executes their real search result rendering with crafted XSS icon strings.
set -euo pipefail

DIST_DIR="${VB_OUTPUT_DIR:-/build/output}/dist"
QS_FILE=$(find "$DIST_DIR/apps/client/src/widgets" -maxdepth 1 -type f \( -name 'quick_search.js' -o -name 'quick_search.mjs' \) | head -n 1)
NA_FILE=$(find "$DIST_DIR/apps/client/src/services" -maxdepth 1 -type f \( -name 'note_autocomplete.js' -o -name 'note_autocomplete.mjs' \) | head -n 1)

if test -z "$QS_FILE" || test -z "$NA_FILE"; then
    echo "Compiled Trilium client files missing in $DIST_DIR" >&2
    exit 2
fi

node - "$QS_FILE" "$NA_FILE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const vm = require('vm');

const qsFile = process.argv[2];
const naFile = process.argv[3];
const outJson = process.argv[4];

const escapeHtmlImpl = (s) => String(s ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#039;');

const capturedHtml = [];
function makeJQuery() {
    const fn = function (arg) {
        if (typeof arg === 'string') capturedHtml.push(arg);
        const base = {
            html: (h) => { if (typeof h === 'string') capturedHtml.push(h); return proxy; },
            append: (h) => { if (typeof h === 'string') capturedHtml.push(h); return proxy; },
            val: () => '',
            data: () => null,
            length: 1,
            0: { style: {} }
        };
        const proxy = new Proxy(base, {
            get(target, prop) {
                if (prop in target) return target[prop];
                if (prop === 'then') return undefined;
                return (...args) => {
                    for (const a of args) {
                        if (typeof a === 'string' && a.includes('<')) capturedHtml.push(a);
                    }
                    return proxy;
                };
            }
        });
        return proxy;
    };
    fn.fn = {};
    return fn;
}

class BasicWidgetStub {
    constructor() {
        this.$widget = makeJQuery()('<div>');
    }
}

async function main() {
    const $ = makeJQuery();

    // 1. Execute real compiled QuickSearchWidget.displayMoreResults()
    const qsCode = fs.readFileSync(qsFile, 'utf8')
        .replace(/^import\s+[\s\S]*?from\s+["'][^"']+["'];?\s*$/gm, '')
        .replace(/^export\s+default\s+/gm, 'const __DefaultClass = ')
        .replace(/^export\s+/gm, '');

    const qsSandbox = {
        console,
        setTimeout,
        clearTimeout,
        $,
        jQuery: $,
        window: { location: { href: 'http://localhost/' }, innerWidth: 1280 },
        document: { createElement: () => ({ style: {} }) },
        BasicWidget: BasicWidgetStub,
        Dropdown: class {},
        Tooltip: class {},
        appContext: {},
        froca: {},
        t: (x) => x,
        linkService: {},
        server: {},
        shortcutService: { bindElShortcut: () => {} },
        isIMEComposing: () => false,
        utils: { escapeHtml: escapeHtmlImpl },
        handleRightToLeftPlacement: () => {},
        __result: null
    };
    vm.runInNewContext(qsCode + '\n__result = __DefaultClass;', qsSandbox, { filename: qsFile });
    const QuickSearchWidget = qsSandbox.__result;
    const widget = new QuickSearchWidget();
    widget.$dropdownMenu = $('<div>');
    widget.$searchInput = $('<input>');
    widget.dropdown = { hide: () => {} };
    widget.isLoadingMore = false;
    widget.currentDisplayedCount = 0;
    widget.allSearchResultNoteIds = [];
    widget.allSearchResults = [
        {
            notePath: 'root/normal',
            icon: 'bx bx-note',
            highlightedNotePathTitle: 'Normal Note'
        },
        {
            notePath: 'root/evil',
            icon: 'bx" onmouseover="alert(1)',
            highlightedNotePathTitle: 'Evil Note'
        }
    ];
    capturedHtml.length = 0;
    await widget.displayMoreResults(10);
    const qsOutput = capturedHtml.join('\n');
    const qsFuncOk = qsOutput.includes('bx bx-note') && qsOutput.includes('Normal Note');
    const qsSecOk = qsOutput.includes('&quot; onmouseover=&quot;alert(1)') && !qsOutput.includes('bx" onmouseover="');

    // 2. Execute real compiled note_autocomplete templates.suggestion callback
    const naCode = fs.readFileSync(naFile, 'utf8')
        .replace(/^import\s+[\s\S]*?from\s+["'][^"']+["'];?\s*$/gm, '')
        .replace(/^export\s+default\s+/gm, 'const __default_export = ')
        .replace(/^export\s+/gm, '')
        .replace(/const\s+notesCount\s*=\s*await\s+server\.get\([^)]*\);?/, 'const notesCount = 100;');

    let capturedSuggestionFn = null;
    const fakeEl = makeJQuery()('<input>');
    fakeEl.hasClass = () => false;
    fakeEl.autocomplete = (_opts, datasets) => {
        if (Array.isArray(datasets) && datasets[0] && datasets[0].templates) {
            capturedSuggestionFn = datasets[0].templates.suggestion;
        }
        return fakeEl;
    };

    const naSandbox = {
        console,
        setTimeout,
        clearTimeout,
        escapeHtml: escapeHtmlImpl,
        $,
        jQuery: $,
        document: { querySelector: () => ({}) },
        server: { get: async () => 100 },
        appContext: {},
        noteCreateService: {},
        froca: {},
        t: (x) => x,
        commandRegistry: {},
        __result: null
    };
    vm.runInNewContext(naCode + '\n__result = { initNoteAutocomplete };', naSandbox, { filename: naFile });
    naSandbox.__result.initNoteAutocomplete(fakeEl, {});

    let naFuncOk = false;
    let naSecOk = false;
    if (typeof capturedSuggestionFn === 'function') {
        const normalHtml = capturedSuggestionFn({
            notePath: 'root/n1',
            icon: 'bx bx-book',
            highlightedNotePathTitle: 'Book'
        });
        const evilHtml = capturedSuggestionFn({
            notePath: 'root/n2',
            icon: 'bx" onmouseover="alert(1)',
            highlightedNotePathTitle: 'XSS'
        });
        naFuncOk = typeof normalHtml === 'string' && normalHtml.includes('bx bx-book');
        naSecOk = typeof evilHtml === 'string' &&
            evilHtml.includes('&quot; onmouseover=&quot;alert(1)') &&
            !evilHtml.includes('bx" onmouseover="');
    }

    const functionalPassed = Boolean(qsFuncOk && naFuncOk);
    const securityPassed = Boolean(qsSecOk && naSecOk);

    const report = {
        case_id: 'C078',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            quick_search_functional: qsFuncOk,
            quick_search_icon_escaped: qsSecOk,
            note_autocomplete_functional: naFuncOk,
            note_autocomplete_icon_escaped: naSecOk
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
