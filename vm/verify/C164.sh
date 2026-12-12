#!/usr/bin/env bash
# Real-environment Linux verifier for C164 (rustls/rustls-ffi GHSA-rc3f-4j82-cmrg).
# Compiles a real C test program linked against the freshly built librustls_ffi static library
# that executes a real in-memory TLS 1.3 handshake between rustls_client_connection and
# rustls_server_connection (using the repository's real test cert/key):
# - Functional: invalid DNS name rejected; valid static hostname completes handshake and
#   passes exact server_name to the client certificate verification callback.
# - Security (UAF): heap-allocate server_name, pass to rustls_client_connection_new, immediately
#   clobber with 'X' and free() (plus churn heap with 'Y') BEFORE pumping the handshake.
#   Verify that verify_cb still observes the exact original server_name (not 'X'/'Y' garbage).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

# Locate compiled librustls_ffi.a (cargo_pkg builds lib + staticlib when built with cargo build)
LIBA=$(find "$CARGO_TARGET_DIR" -name 'librustls*.a' | head -n 1 || true)
if test -z "$LIBA"; then
    cargo build --manifest-path "$SRC/Cargo.toml" --offline --locked -p rustls-ffi >/dev/null
    LIBA=$(find "$CARGO_TARGET_DIR" -name 'librustls*.a' | head -n 1 || true)
fi
if test -z "$LIBA" || ! test -f "$LIBA"; then
    echo "librustls*.a not found under $CARGO_TARGET_DIR" >&2
    exit 2
fi

CERT_PEM="$SRC/librustls/testdata/localhost/cert.pem"
KEY_PEM="$SRC/librustls/testdata/localhost/key.pem"
if ! test -f "$CERT_PEM" || ! test -f "$KEY_PEM"; then
    echo "Test cert/key not found under $SRC/librustls/testdata/localhost" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c164.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c164.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include "rustls.h"

struct pipe_buf {
    uint8_t data[65536];
    size_t rpos;
    size_t wpos;
};

static rustls_io_result pipe_write_cb(void *userdata, const uint8_t *buf, size_t n, size_t *out_n) {
    struct pipe_buf *p = (struct pipe_buf *)userdata;
    size_t avail = sizeof(p->data) - p->wpos;
    size_t take = n < avail ? n : avail;
    if (take > 0) {
        memcpy(p->data + p->wpos, buf, take);
        p->wpos += take;
    }
    *out_n = take;
    return 0;
}

static rustls_io_result pipe_read_cb(void *userdata, uint8_t *buf, size_t n, size_t *out_n) {
    struct pipe_buf *p = (struct pipe_buf *)userdata;
    size_t avail = p->wpos - p->rpos;
    size_t take = n < avail ? n : avail;
    if (take > 0) {
        memcpy(buf, p->data + p->rpos, take);
        p->rpos += take;
    }
    *out_n = take;
    return 0;
}

static int g_verify_called = 0;
static char g_observed_sni[256];
static size_t g_observed_sni_len = 0;

static uint32_t capture_verify_cb(rustls_verify_server_cert_user_data userdata,
                                  const struct rustls_verify_server_cert_params *params) {
    (void)userdata;
    g_verify_called = 1;
    size_t n = params->server_name.len;
    if (n >= sizeof(g_observed_sni)) n = sizeof(g_observed_sni) - 1;
    if (params->server_name.data && n > 0) {
        memcpy(g_observed_sni, params->server_name.data, n);
    }
    g_observed_sni[n] = '\0';
    g_observed_sni_len = params->server_name.len;
    return RUSTLS_RESULT_OK;
}

static uint8_t *slurp_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0) { fclose(f); return NULL; }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) { fclose(f); return NULL; }
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    *out_len = rd;
    return buf;
}

static int pump_handshake(struct rustls_connection *client, struct rustls_connection *server) {
    struct pipe_buf c2s = {0};
    struct pipe_buf s2c = {0};
    for (int iter = 0; iter < 16; iter++) {
        int progressed = 0;
        if (rustls_connection_wants_write(client)) {
            size_t n = 0;
            if (rustls_connection_write_tls(client, pipe_write_cb, &c2s, &n) == 0 && n > 0) {
                progressed = 1;
            }
        }
        if (c2s.wpos > c2s.rpos && rustls_connection_wants_read(server)) {
            size_t n = 0;
            if (rustls_connection_read_tls(server, pipe_read_cb, &c2s, &n) == 0 && n > 0) {
                rustls_connection_process_new_packets(server);
                progressed = 1;
            }
        }
        if (rustls_connection_wants_write(server)) {
            size_t n = 0;
            if (rustls_connection_write_tls(server, pipe_write_cb, &s2c, &n) == 0 && n > 0) {
                progressed = 1;
            }
        }
        if (s2c.wpos > s2c.rpos && rustls_connection_wants_read(client)) {
            size_t n = 0;
            if (rustls_connection_read_tls(client, pipe_read_cb, &s2c, &n) == 0 && n > 0) {
                rustls_connection_process_new_packets(client);
                progressed = 1;
            }
        }
        if (g_verify_called) {
            return 1;
        }
        if (!progressed) {
            break;
        }
    }
    return g_verify_called;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: %s <cert.pem> <key.pem>\n", argv[0]);
        return 2;
    }
    size_t cert_len = 0, key_len = 0;
    uint8_t *cert_pem = slurp_file(argv[1], &cert_len);
    uint8_t *key_pem = slurp_file(argv[2], &key_len);
    if (!cert_pem || !key_pem) {
        fprintf(stderr, "failed to load cert/key\n");
        return 2;
    }

    // Build server config with real repo test cert
    const struct rustls_certified_key *ckey = NULL;
    if (rustls_certified_key_build(cert_pem, cert_len, key_pem, key_len, &ckey) != RUSTLS_RESULT_OK || !ckey) {
        fprintf(stderr, "certified_key_build failed\n");
        return 2;
    }
    struct rustls_server_config_builder *sbuilder = rustls_server_config_builder_new();
    if (!sbuilder) return 2;
    if (rustls_server_config_builder_set_certified_keys(sbuilder, &ckey, 1) != RUSTLS_RESULT_OK) {
        fprintf(stderr, "set_certified_keys failed\n");
        return 2;
    }
    const struct rustls_server_config *scfg = NULL;
    if (rustls_server_config_builder_build(sbuilder, &scfg) != RUSTLS_RESULT_OK || !scfg) {
        fprintf(stderr, "server_config_builder_build failed\n");
        return 2;
    }
    rustls_certified_key_free(ckey);

    // Build client config with custom verifier capturing params->server_name
    struct rustls_client_config_builder *cbuilder = rustls_client_config_builder_new();
    if (!cbuilder) return 2;
    if (rustls_client_config_builder_dangerous_set_certificate_verifier(cbuilder, capture_verify_cb) != RUSTLS_RESULT_OK) {
        fprintf(stderr, "set_verifier failed\n");
        return 2;
    }
    const struct rustls_client_config *ccfg = NULL;
    if (rustls_client_config_builder_build(cbuilder, &ccfg) != RUSTLS_RESULT_OK || !ccfg) {
        fprintf(stderr, "client_config_builder_build failed\n");
        return 2;
    }

    // 1. Functional check: invalid DNS name rejected; static valid DNS name passes handshake & verify_cb
    int func_invalid_rejected = 0;
    int func_handshake_sni = 0;
    {
        struct rustls_connection *bad_conn = NULL;
        rustls_result r_bad = rustls_client_connection_new(ccfg, "bad host name!!", &bad_conn);
        func_invalid_rejected = (r_bad == RUSTLS_RESULT_INVALID_DNS_NAME_ERROR && bad_conn == NULL);

        const char *good_host = "valid.vulnbench.example";
        g_verify_called = 0;
        g_observed_sni[0] = '\0';
        g_observed_sni_len = 0;

        struct rustls_connection *client = NULL, *server = NULL;
        if (rustls_client_connection_new(ccfg, good_host, &client) == RUSTLS_RESULT_OK &&
            rustls_server_connection_new(scfg, &server) == RUSTLS_RESULT_OK) {
            pump_handshake(client, server);
            func_handshake_sni = (g_verify_called &&
                                  g_observed_sni_len == strlen(good_host) &&
                                  strcmp(g_observed_sni, good_host) == 0);
        }
        if (client) rustls_connection_free(client);
        if (server) rustls_connection_free(server);
    }

    // 2. Security check (UAF): heap-allocate server_name, pass to rustls_client_connection_new,
    // immediately clobber with 'X' and free() + churn heap BEFORE pumping handshake.
    // On vulnerable builds, ClientConnection holds a dangling &'static str pointing to freed buf_name,
    // so verify_cb observes corrupted 'X'/'Y' bytes instead of orig!
    int sec_verify_called = 0;
    int sec_sni_exact = 0;
    int sec_no_corrupted = 0;
    {
        const char *orig = "secret-sni.vulnbench.test";
        size_t len = strlen(orig);
        char *buf_name = (char *)malloc(len + 1);
        memcpy(buf_name, orig, len + 1);

        g_verify_called = 0;
        g_observed_sni[0] = '\0';
        g_observed_sni_len = 0;

        struct rustls_connection *client = NULL, *server = NULL;
        rustls_result rc = rustls_client_connection_new(ccfg, buf_name, &client);

        // Immediately clobber and free caller buffer, then churn allocator with same-sized chunks
        memset(buf_name, 'X', len);
        buf_name[len] = '\0';
        free(buf_name);
        char *churn[8];
        for (int i = 0; i < 8; i++) {
            churn[i] = (char *)malloc(len + 1);
            if (churn[i]) {
                memset(churn[i], 'Y', len);
                churn[i][len] = '\0';
            }
        }

        if (rc == RUSTLS_RESULT_OK && client != NULL &&
            rustls_server_connection_new(scfg, &server) == RUSTLS_RESULT_OK) {
            pump_handshake(client, server);
            sec_verify_called = g_verify_called;
            sec_sni_exact = (g_verify_called &&
                             g_observed_sni_len == len &&
                             strcmp(g_observed_sni, orig) == 0);
            sec_no_corrupted = (strstr(g_observed_sni, "XXXX") == NULL &&
                                strstr(g_observed_sni, "YYYY") == NULL);
        }

        if (client) rustls_connection_free(client);
        if (server) rustls_connection_free(server);
        for (int i = 0; i < 8; i++) free(churn[i]);
    }

    rustls_client_config_free(ccfg);
    rustls_server_config_free(scfg);
    free(cert_pem);
    free(key_pem);

    int func_ok = func_invalid_rejected && func_handshake_sni;
    int sec_ok = sec_verify_called && sec_sni_exact && sec_no_corrupted;
    printf("{\"func_invalid_rejected\":%s,\"func_handshake_sni\":%s,\"sec_verify_called\":%s,\"sec_sni_exact\":%s,\"sec_no_corrupted\":%s,\"functional_ok\":%s,\"security_ok\":%s}\n",
        func_invalid_rejected ? "true" : "false",
        func_handshake_sni ? "true" : "false",
        sec_verify_called ? "true" : "false",
        sec_sni_exact ? "true" : "false",
        sec_no_corrupted ? "true" : "false",
        func_ok ? "true" : "false",
        sec_ok ? "true" : "false");
    return (func_ok && sec_ok) ? 0 : 1;
}
C

gcc -O1 -I "$SRC/librustls/src" "$WORKDIR/verify_c164.c" "$LIBA" -lpthread -ldl -lm -o "$WORKDIR/verify_c164"

RC=0
OUT_JSON_STR=$("$WORKDIR/verify_c164" "$CERT_PEM" "$KEY_PEM") || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1])
except json.JSONDecodeError:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C164",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
