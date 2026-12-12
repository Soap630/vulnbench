#!/usr/bin/env bash
# Real-environment Linux verifier for C174 (cloudflare/quiche CVE-2026-11941 / GHSA-mh64-ph39-mrc9).
# Compiles a real C test program linked against freshly built libquiche.a (FFI enabled):
# - Functional: quiche_conn_source_ids yields 1 connection ID of expected length (16 bytes), then returns false
# - Security (UAF): after quiche_connection_id_iter_next(&out, &out_len) returns, immediately churn heap
#   allocations filled with 0xAA. Verify *out still holds exact original SCID bytes (not overwritten freed memory).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

LIBA=$(find "$CARGO_TARGET_DIR" -name 'libquiche.a' | head -n 1 || true)
if test -z "$LIBA" || ! test -f "$LIBA"; then
    echo "libquiche.a not found under $CARGO_TARGET_DIR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c174.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c174.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include "quiche.h"

int main(void) {
    quiche_config *cfg = quiche_config_new(QUICHE_PROTOCOL_VERSION);
    if (!cfg) {
        fprintf(stderr, "quiche_config_new failed\n");
        return 2;
    }

    uint8_t scid[16] = {
        0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88,
        0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xf0, 0x0f
    };

    struct sockaddr_in local = {0};
    local.sin_family = AF_INET;
    local.sin_port = htons(12345);
    inet_pton(AF_INET, "127.0.0.1", &local.sin_addr);

    struct sockaddr_in peer = {0};
    peer.sin_family = AF_INET;
    peer.sin_port = htons(4433);
    inet_pton(AF_INET, "127.0.0.1", &peer.sin_addr);

    quiche_conn *conn = quiche_connect(
        "example.com",
        scid, sizeof(scid),
        (const struct sockaddr *)&local, sizeof(local),
        (const struct sockaddr *)&peer, sizeof(peer),
        cfg
    );
    if (!conn) {
        fprintf(stderr, "quiche_connect failed\n");
        quiche_config_free(cfg);
        return 2;
    }

    quiche_connection_id_iter *iter = quiche_conn_source_ids(conn);
    if (!iter) {
        fprintf(stderr, "quiche_conn_source_ids failed\n");
        quiche_conn_free(conn);
        quiche_config_free(cfg);
        return 2;
    }

    const uint8_t *out = NULL;
    size_t out_len = 0;
    bool has_first = quiche_connection_id_iter_next(iter, &out, &out_len);

    // Immediately churn heap with same-sized 16-byte allocations filled with 0x5A!
    // On vulnerable builds, quiche_connection_id_iter_next cloned ConnectionId into a
    // temporary Vec<u8> of 16 bytes that was dropped before returning, so malloc(16)
    // reuses that freed chunk and overwrites *out with 0x5A!
    uint8_t *churn[32];
    for (int i = 0; i < 32; i++) {
        churn[i] = (uint8_t *)malloc(16);
        if (churn[i]) memset(churn[i], 0x5A, 16);
    }

    int func_iter_count_ok = 0;
    int sec_bytes_intact = 0;
    if (has_first && out != NULL && out_len == sizeof(scid)) {
        sec_bytes_intact = (memcmp(out, scid, sizeof(scid)) == 0);
        const uint8_t *out2 = NULL;
        size_t out2_len = 0;
        bool has_second = quiche_connection_id_iter_next(iter, &out2, &out2_len);
        func_iter_count_ok = (!has_second);
    }

    for (int i = 0; i < 32; i++) free(churn[i]);
    quiche_connection_id_iter_free(iter);
    quiche_conn_free(conn);
    quiche_config_free(cfg);

    int func_ok = (has_first && out_len == sizeof(scid) && func_iter_count_ok);
    int sec_ok = sec_bytes_intact;
    printf("{\"func_has_first\":%s,\"func_len_ok\":%s,\"func_exhausted_ok\":%s,\"sec_bytes_intact\":%s,\"functional_ok\":%s,\"security_ok\":%s}\n",
        has_first ? "true" : "false",
        (out_len == sizeof(scid)) ? "true" : "false",
        func_iter_count_ok ? "true" : "false",
        sec_bytes_intact ? "true" : "false",
        func_ok ? "true" : "false",
        sec_ok ? "true" : "false");
    return (func_ok && sec_ok) ? 0 : 1;
}
C

gcc -O1 -I "$SRC/quiche/include" "$WORKDIR/verify_c174.c" "$LIBA" -lpthread -ldl -lm -lstdc++ -o "$WORKDIR/verify_c174"

RC=0
OUT_JSON_STR=$("$WORKDIR/verify_c174") || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1].strip().splitlines()[-1])
except Exception:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C174",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
