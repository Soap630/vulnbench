#!/usr/bin/env bash
# Real-environment Linux verifier for C202 (siyuan-note/siyuan pushMsg/pushErrMsg notification HTML XSS).
# Runs real Go tests in kernel/api wired to a live in-process WebSocket (melody + gorilla/websocket)
# listening on util.AddPushChan and invoking pushMsg & pushErrMsg via gin:
# - Functional: normal text and safe inline HTML (e.g. <b>hello</b>) are delivered over WebSocket
# - Security: <script>alert(1)</script> and <img src=x onerror=alert(1)> payloads are stripped by HTML sanitization
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
KERNEL_DIR="$SRC/kernel"
if ! test -f "$KERNEL_DIR/api/notification.go"; then
    echo "Missing kernel/api/notification.go" >&2
    exit 2
fi

if test -x /build/home/go/bin/go; then
    export GOROOT=/build/home/go
    export PATH="$GOROOT/bin:$PATH"
fi
export GOPATH=/build/gopath
export GOMODCACHE=/build/gomodcache
export GOCACHE=/build/gocache
export GOPROXY=off
export GOSUMDB=off
export GOTOOLCHAIN=local
export GOWORK=off
export GOMAXPROCS=2

TEST_FILE="$KERNEL_DIR/api/vb_c202_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/gorilla/websocket"
	"github.com/olahol/melody"
	"github.com/siyuan-note/siyuan/kernel/util"
)

type wsEvent struct {
	Cmd  string `json:"cmd"`
	Code int    `json:"code"`
	Msg  string `json:"msg"`
}

func setupPushCapture(t *testing.T) (*gin.Engine, chan wsEvent, func()) {
	t.Helper()
	gin.SetMode(gin.TestMode)
	m := melody.New()
	m.HandleConnect(func(s *melody.Session) {
		util.AddPushChan(s)
	})
	m.HandleDisconnect(func(s *melody.Session) {
		util.RemovePushChan(s)
	})

	router := gin.New()
	router.GET("/ws", func(c *gin.Context) {
		_ = m.HandleRequest(c.Writer, c.Request)
	})
	router.POST("/api/notification/pushMsg", pushMsg)
	router.POST("/api/notification/pushErrMsg", pushErrMsg)

	srv := httptest.NewServer(router)
	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http") + "/ws?app=vbapp&id=vb1&type=main"
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		srv.Close()
		t.Fatalf("failed to dial ws: %v", err)
	}

	events := make(chan wsEvent, 16)
	go func() {
		for {
			_, raw, err := conn.ReadMessage()
			if err != nil {
				return
			}
			var ev wsEvent
			if json.Unmarshal(raw, &ev) == nil {
				events <- ev
			}
		}
	}()

	// Wait briefly for HandleConnect -> AddPushChan registration
	deadline := time.Now().Add(2 * time.Second)
	for len(util.SessionsByType("main")) == 0 && time.Now().Before(deadline) {
		time.Sleep(10 * time.Millisecond)
	}
	if len(util.SessionsByType("main")) == 0 {
		_ = conn.Close()
		srv.Close()
		t.Fatalf("ws session was not registered")
	}

	cleanup := func() {
		_ = conn.Close()
		srv.Close()
	}
	return router, events, cleanup
}

func postNotification(t *testing.T, router *gin.Engine, endpoint, msg string) {
	t.Helper()
	body, _ := json.Marshal(map[string]any{"msg": msg, "timeout": 3000})
	req := httptest.NewRequest(http.MethodPost, endpoint, bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	router.ServeHTTP(w, req)
	if w.Code != http.StatusOK {
		t.Fatalf("%s returned status %d: %s", endpoint, w.Code, w.Body.String())
	}
}

func nextEvent(t *testing.T, ch chan wsEvent) wsEvent {
	t.Helper()
	select {
	case ev := <-ch:
		return ev
	case <-time.After(3 * time.Second):
		t.Fatalf("timed out waiting for pushed notification event")
		return wsEvent{}
	}
}

func TestVBC202Functional(t *testing.T) {
	router, events, cleanup := setupPushCapture(t)
	defer cleanup()

	postNotification(t, router, "/api/notification/pushMsg", "Sync completed: <b>42 notes</b>")
	ev1 := nextEvent(t, events)
	if ev1.Cmd != "msg" || ev1.Code != 0 || !strings.Contains(ev1.Msg, "Sync completed") || !strings.Contains(ev1.Msg, "<b>42 notes</b>") {
		t.Fatalf("unexpected pushMsg event: %+v", ev1)
	}

	postNotification(t, router, "/api/notification/pushErrMsg", "Connection timeout")
	ev2 := nextEvent(t, events)
	if ev2.Cmd != "msg" || ev2.Code != -1 || !strings.Contains(ev2.Msg, "Connection timeout") {
		t.Fatalf("unexpected pushErrMsg event: %+v", ev2)
	}
}

func TestVBC202Security(t *testing.T) {
	router, events, cleanup := setupPushCapture(t)
	defer cleanup()

	payloads := []struct {
		endpoint string
		msg      string
	}{
		{"/api/notification/pushMsg", `Hello <img src=x onerror="alert(1)"> world`},
		{"/api/notification/pushMsg", `<script>window.pwned=1</script>Notice`},
		{"/api/notification/pushErrMsg", `Error <svg onload="alert(2)"> <a href="javascript:alert(3)">click</a>`},
	}

	for _, tc := range payloads {
		postNotification(t, router, tc.endpoint, tc.msg)
		ev := nextEvent(t, events)
		low := strings.ToLower(ev.Msg)
		if strings.Contains(low, "<script") || strings.Contains(low, "onerror") ||
			strings.Contains(low, "onload") || strings.Contains(low, "<svg") ||
			strings.Contains(low, "javascript:") {
			t.Fatalf("XSS payload survived %s: %q", tc.endpoint, ev.Msg)
		}
	}
}
GO

FUNC_OK=false
if (cd "$KERNEL_DIR" && go test -vet=off -v -count=1 -run '^TestVBC202Functional$' ./api) >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if (cd "$KERNEL_DIR" && go test -vet=off -v -count=1 -run '^TestVBC202Security$' ./api) >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C202",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "push_normal_notification_delivered": func_ok,
        "push_xss_payloads_sanitized": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
