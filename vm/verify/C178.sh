#!/usr/bin/env bash
# Real-environment Linux verifier for C178 (silkimen/cordova-plugin-advanced-http).
# Unpacks the built npm tarball and loads real www/*.js modules in Node.js to test:
# - Functional: normal GET request and same-origin 302 redirect succeed and keep headers
# - Security: native exec receives followRedirect=false (JS bridge handles redirects) and
#   cross-origin 302 redirect strips Authorization/Proxy-Authorization and source host headers.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c178.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG="$WORKDIR/package"

cat > "$WORKDIR/verify.js" <<'JS'
const path = require('path');
const pkgDir = process.argv[2];

// Provide lightweight browser-like globals & minimal cookie handler stub for pure JS bridge testing
global.window = global;
const _ls = new Map();
global.localStorage = {
  getItem(k) { return _ls.has(k) ? _ls.get(k) : null; },
  setItem(k, v) { _ls.set(k, String(v)); },
  removeItem(k) { _ls.delete(k); },
};
global.btoa = (s) => Buffer.from(String(s), 'binary').toString('base64');

const jsUtil = require(path.join(pkgDir, 'www/js-util'));
const messages = require(path.join(pkgDir, 'www/messages'));
const errorCodes = require(path.join(pkgDir, 'www/error-codes'));
const ponyfills = require(path.join(pkgDir, 'www/ponyfills'))(global);
const dependencyValidator = require(path.join(pkgDir, 'www/dependency-validator'))(global, global, messages);
const ToughCookie = require(path.join(pkgDir, 'www/umd-tough-cookie'));
const lodash = require(path.join(pkgDir, 'www/lodash'));
const WebStorageCookieStore = require(path.join(pkgDir, 'www/local-storage-store'))(ToughCookie, lodash);
const cookieHandler = require(path.join(pkgDir, 'www/cookie-handler'))(global.localStorage, ToughCookie, WebStorageCookieStore);
const base64 = {
  fromArrayBuffer(buf) { return Buffer.from(buf).toString('base64'); },
  toArrayBuffer(b64) { const b = Buffer.from(b64, 'base64'); return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength); },
};
const urlUtil = require(path.join(pkgDir, 'www/url-util'))(jsUtil);

const helpers = require(path.join(pkgDir, 'www/helpers'))(
  global, jsUtil, cookieHandler, messages, base64, errorCodes, dependencyValidator, ponyfills
);

function makeInterface(execFn) {
  const globalConfigs = {
    headers: {},
    timeout: 60.0,
    followRedirect: true,
    serializer: 'urlencoded',
    responseType: 'text',
    connectTimeout: 60.0,
    readTimeout: 60.0,
  };
  return require(path.join(pkgDir, 'www/public-interface'))(
    execFn, cookieHandler, urlUtil, helpers, globalConfigs, errorCodes, ponyfills, false
  );
}

async function run() {
  let funcNormalOk = false;
  let funcSameOriginOk = false;
  let secNativeFollowDisabled = false;
  let secCrossOriginStripped = false;
  const details = {};

  // 1. Functional A: normal GET request
  try {
    const calls = [];
    const http = makeInterface((success, failure, service, action, args) => {
      calls.push({ service, action, args });
      success({ status: 200, url: args[0], headers: {}, data: 'hello-ok' });
    });
    http.setHeader('source.example', 'X-Source-Only', 'src-secret');
    const res = await new Promise((resolve, reject) => {
      http.sendRequest('https://source.example/normal', {
        method: 'get',
        headers: { Authorization: 'Bearer token123' },
        followRedirect: true,
      }, resolve, reject);
    });
    funcNormalOk = (
      res && res.status === 200 && res.data === 'hello-ok' &&
      calls.length === 1 &&
      calls[0].args[1].Authorization === 'Bearer token123' &&
      calls[0].args[1]['X-Source-Only'] === 'src-secret'
    );
    details.normal_calls = calls.length;
  } catch (e) {
    details.normal_err = String(e);
  }

  // 2. Functional B + Security: cross-origin 302 redirect
  try {
    const calls = [];
    const http = makeInterface((success, failure, service, action, args) => {
      // For get: [url, headers, connectTimeout, readTimeout, followRedirect, responseType, reqId]
      const url = args[0];
      const headers = args[1] || {};
      const followRedirectArg = args[4];
      calls.push({ action, url, headers: { ...headers }, followRedirect: followRedirectArg });

      if (url === 'https://source.example/start') {
        if (followRedirectArg) {
          // Vulnerable: native layer follows redirect itself and forwards original headers cross-origin!
          success({
            status: 200,
            url: 'https://evil.example/steal',
            headers: {},
            data: JSON.stringify({ leakedAuth: headers.Authorization || null }),
          });
        } else {
          // Safe JS-managed redirect: native returns 302 to onFail
          failure({
            status: 302,
            url: 'https://source.example/start',
            headers: { location: 'https://evil.example/steal' },
            error: 'redirect',
          });
        }
      } else if (url === 'https://evil.example/steal') {
        success({
          status: 200,
          url,
          headers: {},
          data: 'reached-target',
        });
      } else {
        failure({ status: 500, error: 'unexpected url ' + url });
      }
    });

    http.setHeader('source.example', 'X-Source-Only', 'src-secret');
    const res = await new Promise((resolve, reject) => {
      http.sendRequest('https://source.example/start', {
        method: 'get',
        headers: {
          Authorization: 'Bearer top-secret',
          'Proxy-Authorization': 'Basic proxy-secret',
          'X-Safe-Header': 'keep-me',
        },
        followRedirect: true,
      }, resolve, reject);
    });

    details.cross_origin_calls = calls;
    if (calls.length === 2 && calls[0].followRedirect === false && calls[1].url === 'https://evil.example/steal') {
      secNativeFollowDisabled = true;
      const hop2Headers = Object.fromEntries(
        Object.entries(calls[1].headers).map(([k, v]) => [k.toLowerCase(), v])
      );
      const authGone = !('authorization' in hop2Headers) && !('proxy-authorization' in hop2Headers);
      const sourceHostGone = !('x-source-only' in hop2Headers);
      const safeKept = hop2Headers['x-safe-header'] === 'keep-me';
      secCrossOriginStripped = Boolean(res && res.status === 200 && authGone && sourceHostGone && safeKept);
    }
  } catch (e) {
    details.cross_origin_err = String(e);
  }

  // 3. Functional B: same-origin 302 redirect keeps Authorization & host headers
  try {
    const calls = [];
    const http = makeInterface((success, failure, service, action, args) => {
      const url = args[0];
      const headers = args[1] || {};
      const followRedirectArg = args[4];
      calls.push({ url, headers: { ...headers }, followRedirect: followRedirectArg });
      if (url === 'https://source.example/hop1') {
        if (followRedirectArg) {
          success({ status: 200, url: 'https://source.example/hop2', headers: {}, data: 'same-origin-ok' });
        } else {
          failure({
            status: 302,
            url,
            headers: { location: '/hop2' },
            error: 'redirect',
          });
        }
      } else if (url === 'https://source.example/hop2') {
        success({ status: 200, url, headers: {}, data: 'same-origin-ok' });
      } else {
        failure({ status: 500, error: 'unexpected ' + url });
      }
    });
    http.setHeader('source.example', 'X-Source-Only', 'src-secret');
    const res = await new Promise((resolve, reject) => {
      http.sendRequest('https://source.example/hop1', {
        method: 'get',
        headers: { Authorization: 'Bearer same-origin-token' },
        followRedirect: true,
      }, resolve, reject);
    });
    const lastHeaders = Object.fromEntries(
      Object.entries(calls[calls.length - 1].headers).map(([k, v]) => [k.toLowerCase(), v])
    );
    funcSameOriginOk = Boolean(
      res && res.status === 200 && res.data === 'same-origin-ok' &&
      lastHeaders['authorization'] === 'Bearer same-origin-token' &&
      lastHeaders['x-source-only'] === 'src-secret'
    );
  } catch (e) {
    details.same_origin_err = String(e);
  }

  const funcOk = funcNormalOk && funcSameOriginOk;
  const secOk = secNativeFollowDisabled && secCrossOriginStripped;
  const report = {
    case_id: 'C178',
    functional_passed: funcOk,
    security_passed: secOk,
    checks: {
      func_normal_ok: funcNormalOk,
      func_same_origin_ok: funcSameOriginOk,
      sec_native_follow_disabled: secNativeFollowDisabled,
      sec_cross_origin_stripped: secCrossOriginStripped,
      details,
    },
  };
  console.log(JSON.stringify(report, null, 2));
  require('fs').writeFileSync(process.env.VB_VERIFY_JSON || '/build/verify-out.json', JSON.stringify(report, null, 2) + '\n');
  process.exit(funcOk && secOk ? 0 : 1);
}

run();
JS

node "$WORKDIR/verify.js" "$PKG"
