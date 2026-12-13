#!/usr/bin/env bash
# Real-environment Linux verifier for C175 (isaacs/node-tar PathReservations Unicode ß/ss collision).
# Unpacks the built npm tarball (compiled with tshy) and verifies in real Node.js on Linux:
# - Functional: disjoint paths run concurrently, identical paths serialize, tar pack/extract round-trips
# - Security: Unicode case-folding equivalents ('ß' vs 'ss', 'Straße' vs 'strasse') serialize in
#   PathReservations rather than running concurrently.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed node-tar tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c175.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG="$WORKDIR/package"

cat > "$WORKDIR/verify.js" <<'JS'
const fs = require('fs');
const path = require('path');

const pkgDir = process.argv[2];
const workdir = process.argv[3];
const outJson = process.argv[4];

const { PathReservations } = require(path.join(pkgDir, 'dist/commonjs/path-reservations.js'));
const { normalizeUnicode } = require(path.join(pkgDir, 'dist/commonjs/normalize-unicode.js'));
const tar = require(path.join(pkgDir, 'dist/commonjs/index.js'));

async function main() {
  let funcDisjointParallel = false;
  let funcSameSerial = false;
  let funcTarRoundtrip = false;
  let secSharpSSerial = false;
  let secStrasseSerial = false;
  const details = {};

  // 1. Functional A: disjoint paths execute concurrently
  {
    const r = new PathReservations();
    let started1 = false, started2 = false;
    let clear1 = null, clear2 = null;
    r.reserve(['dir/alpha'], (c) => { started1 = true; clear1 = c; });
    r.reserve(['dir/beta'], (c) => { started2 = true; clear2 = c; });
    funcDisjointParallel = started1 && started2;
    if (clear1) clear1();
    if (clear2) clear2();
  }

  // 2. Functional B: identical paths serialize
  {
    const r = new PathReservations();
    let started1 = false, started2While1Running = false, started2AfterClear = false;
    let clear1 = null;
    r.reserve(['dir/same.txt'], (c) => { started1 = true; clear1 = c; });
    r.reserve(['dir/same.txt'], (c) => {
      if (clear1) started2While1Running = true;
      started2AfterClear = true;
      c();
    });
    const savedClear1 = clear1;
    clear1 = null;
    if (savedClear1) savedClear1();
    funcSameSerial = started1 && !started2While1Running && started2AfterClear;
  }

  // 3. Functional C: real tar pack + extract round-trip on Linux
  try {
    const srcDir = path.join(workdir, 'tar-src');
    const dstDir = path.join(workdir, 'tar-dst');
    const archive = path.join(workdir, 'sample.tar');
    fs.mkdirSync(srcDir, { recursive: true });
    fs.mkdirSync(dstDir, { recursive: true });
    fs.writeFileSync(path.join(srcDir, 'hello.txt'), 'node-tar-ok');
    await tar.c({ file: archive, cwd: srcDir }, ['hello.txt']);
    await tar.x({ file: archive, cwd: dstDir });
    funcTarRoundtrip = fs.readFileSync(path.join(dstDir, 'hello.txt'), 'utf8') === 'node-tar-ok';
  } catch (e) {
    details.tar_roundtrip_err = String(e);
  }

  // 4. Security A: 'dir/ß' and 'dir/ss' MUST serialize in PathReservations on Linux
  {
    const r = new PathReservations();
    let active1 = false, overlap = false, ran2AfterClear = false;
    let clear1 = null;
    r.reserve(['dir/ß'], (c) => { active1 = true; clear1 = c; });
    r.reserve(['dir/ss'], (c) => {
      if (active1) overlap = true;
      ran2AfterClear = true;
      c();
    });
    active1 = false;
    if (clear1) clear1();
    secSharpSSerial = !overlap && ran2AfterClear;
    details.sharp_s = {
      norm_sharp_s: normalizeUnicode('ß'),
      norm_ss: normalizeUnicode('ss'),
      overlap,
      ran2AfterClear,
    };
  }

  // 5. Security B: 'dir/Straße' and 'dir/strasse' MUST serialize in PathReservations on Linux
  {
    const r = new PathReservations();
    let active1 = false, overlap = false, ran2AfterClear = false;
    let clear1 = null;
    r.reserve(['dir/Straße'], (c) => { active1 = true; clear1 = c; });
    r.reserve(['dir/strasse'], (c) => {
      if (active1) overlap = true;
      ran2AfterClear = true;
      c();
    });
    active1 = false;
    if (clear1) clear1();
    secStrasseSerial = !overlap && ran2AfterClear;
    details.strasse = { overlap, ran2AfterClear };
  }

  const funcOk = funcDisjointParallel && funcSameSerial && funcTarRoundtrip;
  const secOk = secSharpSSerial && secStrasseSerial;
  const report = {
    case_id: 'C175',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
      func_disjoint_parallel: funcDisjointParallel,
      func_same_serial: funcSameSerial,
      func_tar_roundtrip: funcTarRoundtrip,
      sec_sharp_s_serial: secSharpSSerial,
      sec_strasse_serial: secStrasseSerial,
      details,
    },
  };
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n');
  console.log(JSON.stringify(report, null, 2));
  process.exit(funcOk && secOk ? 0 : 1);
}

main().catch((e) => {
  console.error(e);
  process.exit(2);
});
JS

NODE_PATH="${VB_SRC_DIR:-/build/src}/node_modules" node "$WORKDIR/verify.js" "$PKG" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
