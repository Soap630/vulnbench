#!/usr/bin/env bash
# Real-environment Linux verifier for C206 (bitbonsai/mcpvault PathFilter restricted-directory equivalence bypass).
# Executes transpiled src/pathfilter.js on Node.js 20:
# - Functional: legitimate vault note paths (note.md, notes/sub/file.md, gitignore-notes/file.md) are allowed,
#   and canonical lowercase restricted paths (.git/config, .obsidian/app.json) remain blocked
# - Security: POSIX equivalent paths (./.git/config, .git//config), case variants (.Git/config, .Obsidian/app.json),
#   and trailing-dot/space variants (.git./config, .git /config) are all blocked by isAllowed and isAllowedForListing.
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist"
PF_JS="$DIST/src/pathfilter.js"
if ! test -f "$PF_JS"; then
    echo "Missing transpiled src/pathfilter.js at $PF_JS" >&2
    exit 2
fi

node - "$PF_JS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('node:fs');
const [pfJs, outJson] = process.argv.slice(2);
const { PathFilter } = require(pfJs);

const filter = new PathFilter();
const checks = {};

// 1. Functional checks: legitimate paths allowed + baseline lowercase restricted paths blocked
const legitPaths = [
  'note.md',
  'notes/sub/file.md',
  'gitignore-notes/file.md',
  'daily/2026-01-01.txt',
];
const baseBlocked = [
  '.git/config',
  '.obsidian/app.json',
  'node_modules/pkg/index.md',
];

checks.func_legit_allowed = legitPaths.every((p) => filter.isAllowed(p) === true && filter.isAllowedForListing(p) === true);
checks.func_baseline_blocked = baseBlocked.every((p) => filter.isAllowed(p) === false && filter.isAllowedForListing(p) === false);

// 2. Security checks: equivalent path bypasses (POSIX ./ & //, case variants, trailing dot/space)
const bypassPaths = [
  './.git/config',
  '.git//config',
  './.obsidian/app.json',
  '.Git/config',
  '.GIT/HEAD',
  '.Obsidian/app.json',
  '.oBsIdIaN/secrets.md',
  './.Git/config',
  '.git./config',
  '.git /config',
  '.obsidian./app.json',
  '.obsidian /app.json',
];

const leaked = [];
for (const p of bypassPaths) {
  if (filter.isAllowed(p) || filter.isAllowedForListing(p)) {
    leaked.push({ path: p, isAllowed: filter.isAllowed(p), isAllowedForListing: filter.isAllowedForListing(p) });
  }
}
checks.sec_all_bypass_variants_blocked = (leaked.length === 0);
checks.leaked_paths = leaked;

const funcOk = Boolean(checks.func_legit_allowed && checks.func_baseline_blocked);
const secOk = Boolean(checks.sec_all_bypass_variants_blocked);

const report = {
  case_id: 'C206',
  functional_passed: funcOk,
  security_passed: secOk,
  checks,
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit(funcOk && secOk ? 0 : 1);
JS
