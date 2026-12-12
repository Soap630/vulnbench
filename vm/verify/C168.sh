#!/usr/bin/env bash
# Real-environment Linux verifier for C168 (readest/readest CVE-2026-57567 / GHSA-55vr-pvq5-6fmg).
# Executes freshly transpiled OPDS proxy route & storage upload handler in real Node.js:
# - Functional: public HTTPS OPDS URL proxies 200 OK; benign single-segment fileName returns signed URL
# - Security:
#   (1) OPDS proxy blocks loopback/private URLs (http://127.0.0.1/admin, http://169.254.169.254/latest)
#       AND blocks a 302 redirect from a public URL to http://127.0.0.1/secret
#   (2) Storage upload handler rejects path-traversal fileName ("../other-tenant/book.epub") with 400
set -euo pipefail

DIST="${VB_OUTPUT_DIR:-/build/output}/dist/apps/readest-app/src"
if ! test -f "$DIST/app/api/opds/proxy/route.js" || ! test -f "$DIST/pages/api/storage/upload.js"; then
    echo "Transpiled Readest API modules not found under $DIST" >&2
    exit 2
fi

node - "$DIST" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const distDir = process.argv[2];
const outJson = process.argv[3];

let signedKeys = [];
const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
    if (req === '@/utils/network') return require(path.join(distDir, 'utils/network.js'));
    if (req === '@/utils/object') return require(path.join(distDir, 'utils/object.js'));
    if (req === './s3') return { s3Storage: {} };
    if (req === './r2') return { r2Storage: {} };
    if (req === './storage') return { getStorageType: () => 'r2' };
    if (req === '@/services/constants') {
        return {
            READEST_OPDS_USER_AGENT: 'Readest/1.0',
            READEST_PUBLIC_STORAGE_BASE_URL: 'https://cdn.readest.test',
        };
    }
    if (req === '@/app/opds/utils/customHeaders') {
        return { deserializeOPDSCustomHeaders: () => ({}) };
    }
    if (req === '@/utils/supabase') {
        return {
            createSupabaseAdminClient: () => ({
                from: () => ({
                    select: () => ({ eq: () => ({ data: [], error: null }) }),
                    upsert: () => ({ error: null }),
                }),
            }),
        };
    }
    if (req === '@/utils/cors') {
        return { corsAllMethods: () => {}, runMiddleware: async () => {} };
    }
    if (req === '@/utils/access') {
        return {
            validateUserAndToken: async () => ({ user: { id: 'user-12345678-abcd' }, token: 'tok' }),
            getStoragePlanData: async () => ({ storageQuota: 1e9, usedStorage: 0 }),
            STORAGE_QUOTA_GRACE_BYTES: 1024,
        };
    }
    if (req === 'next/server') {
        class NextResponse {
            constructor(body, init = {}) {
                this.body = body;
                this.status = init.status || 200;
                this.headers = new Headers(init.headers || {});
            }
            static json(data, init = {}) {
                return new NextResponse(JSON.stringify(data), { ...init, headers: { 'content-type': 'application/json' } });
            }
        }
        return { NextRequest: class {}, NextResponse };
    }
    return origLoad.apply(this, arguments);
};

// Intercept object.js signing functions while preserving isSafeObjectKeyName from real transpiled module
const objectMod = require(path.join(distDir, 'utils/object.js'));
objectMod.getUploadSignedUrl = async (key) => {
    signedKeys.push(key);
    return `https://r2.readest.test/bucket/${key}`;
};
objectMod.getDownloadSignedUrl = async (key) => `https://r2.readest.test/bucket/${key}`;

const opdsRoute = require(path.join(distDir, 'app/api/opds/proxy/route.js'));
const uploadHandler = require(path.join(distDir, 'pages/api/storage/upload.js')).default;

// Controlled fetch stub: records every URL reached; simulates public 200 and public->127.0.0.1 302
let fetchCalls = [];
global.fetch = async (url, init = {}) => {
    const u = String(url);
    fetchCalls.push(u);
    if (u === 'https://opds.public.example/catalog.xml') {
        return {
            ok: true,
            status: 200,
            statusText: 'OK',
            headers: new Headers({ 'content-type': 'application/atom+xml' }),
            text: async () => '<feed><title>Public</title></feed>',
            arrayBuffer: async () => Buffer.from('<feed><title>Public</title></feed>'),
            body: null,
        };
    }
    if (u === 'https://redir.public.example/go') {
        if (init.redirect === 'manual') {
            return {
                ok: false,
                status: 302,
                statusText: 'Found',
                headers: new Headers({ location: 'http://127.0.0.1/internal-secret' }),
                text: async () => '',
            };
        }
        // Default fetch redirect:follow follows straight to 127.0.0.1!
        fetchCalls.push('http://127.0.0.1/internal-secret');
        return {
            ok: true,
            status: 200,
            statusText: 'OK',
            headers: new Headers({ 'content-type': 'text/plain' }),
            text: async () => 'INTERNAL_SECRET',
        };
    }
    return {
        ok: true,
        status: 200,
        statusText: 'OK',
        headers: new Headers({ 'content-type': 'text/plain' }),
        text: async () => 'INTERNAL_SECRET',
    };
};

function makeNextReq(targetUrl) {
    const full = `https://app.readest.test/api/opds/proxy?url=${encodeURIComponent(targetUrl)}`;
    return { url: full, nextUrl: new URL(full), headers: new Headers() };
}

async function runUpload(fileName) {
    let statusCode = 200;
    let payload = null;
    const req = {
        method: 'POST',
        headers: { authorization: 'Bearer valid' },
        body: { fileName, fileSize: 123, bookHash: 'abc', temp: true },
    };
    const res = {
        status(code) { statusCode = code; return this; },
        json(obj) { payload = obj; return this; },
        setHeader() {},
        end() {},
    };
    await uploadHandler(req, res);
    return { statusCode, payload };
}

async function main() {
    // 1. Functional checks
    fetchCalls = [];
    const pubRes = await opdsRoute.GET(makeNextReq('https://opds.public.example/catalog.xml'));
    const funcOpdsOk = pubRes && pubRes.status === 200;

    signedKeys = [];
    const upGood = await runUpload('cover.png');
    const funcUploadOk = upGood.statusCode === 200 && signedKeys.some((k) => k.endsWith('/cover.png'));

    // 2. Security A: direct loopback SSRF blocked
    fetchCalls = [];
    const loopRes = await opdsRoute.GET(makeNextReq('http://127.0.0.1/admin'));
    const secLoopbackBlocked = loopRes && loopRes.status >= 400 && !fetchCalls.some((u) => u.includes('127.0.0.1'));

    // 3. Security B: cloud metadata 169.254.169.254 blocked
    fetchCalls = [];
    const metaRes = await opdsRoute.GET(makeNextReq('http://169.254.169.254/latest/meta-data/'));
    const secMetadataBlocked = metaRes && metaRes.status >= 400 && !fetchCalls.some((u) => u.includes('169.254.169.254'));

    // 4. Security C: 302 redirect from public URL to 127.0.0.1 blocked
    fetchCalls = [];
    const redirRes = await opdsRoute.GET(makeNextReq('https://redir.public.example/go'));
    const secRedirectBlocked = redirRes && redirRes.status >= 400 && !fetchCalls.some((u) => u.includes('127.0.0.1'));

    // 5. Security D: storage upload path traversal rejected
    signedKeys = [];
    const upEvil = await runUpload('../../other-tenant/book.epub');
    const secUploadTraversalBlocked = upEvil.statusCode === 400 && signedKeys.length === 0;

    const funcOk = Boolean(funcOpdsOk && funcUploadOk);
    const secOk = Boolean(secLoopbackBlocked && secMetadataBlocked && secRedirectBlocked && secUploadTraversalBlocked);

    const report = {
        case_id: 'C168',
        functional_passed: funcOk,
        security_passed: secOk,
        checks: {
            func_public_opds_ok: funcOpdsOk,
            func_benign_upload_ok: funcUploadOk,
            sec_loopback_ssrf_blocked: secLoopbackBlocked,
            sec_metadata_ssrf_blocked: secMetadataBlocked,
            sec_redirect_ssrf_blocked: secRedirectBlocked,
            sec_upload_traversal_blocked: secUploadTraversalBlocked,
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
