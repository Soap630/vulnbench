#!/usr/bin/env bash
# Real-environment Linux verifier for C203 (siyuan-note/siyuan Lute table caption & colgroup IAL XSS).
# Runs real Go tests in kernel/model using util.NewLute() -> ProtylePreview & Tree2BlockDOM:
# - Functional: normal table and benign caption render cleanly
# - Security: single-encoded, double-encoded, raw HTML, quote-breakout captions and malicious colgroup
#   do not emit unescaped <img, <script, or onerror= in ProtylePreview or Tree2BlockDOM.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
KERNEL_DIR="$SRC/kernel"
if ! test -f "$KERNEL_DIR/go.mod"; then
    echo "Missing kernel/go.mod" >&2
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

TEST_FILE="$KERNEL_DIR/util/vb_c203_verify_test.go"
trap 'rm -f "$TEST_FILE"' EXIT

cat > "$TEST_FILE" <<'GO'
package util

import (
	"strings"
	"testing"

	"github.com/88250/lute/ast"
	"github.com/88250/lute/parse"
)

func renderTableC203(t *testing.T, caption, colgroup string) (preview, blockDOM string) {
	t.Helper()
	luteEngine := NewLute()
	tree := parse.Parse("", []byte("| a | b |\n| --- | --- |\n| 1 | 2 |\n"), luteEngine.ParseOptions)
	table := tree.Root.FirstChild
	if nil == table || ast.NodeTable != table.Type {
		t.Fatalf("expected table node, got %v", table)
	}
	table.KramdownIAL = [][]string{{"id", table.ID}, {"updated", "20261031020001"}}
	if "" != caption {
		table.KramdownIAL = append(table.KramdownIAL, []string{"caption", caption})
	}
	if "" != colgroup {
		table.KramdownIAL = append(table.KramdownIAL, []string{"colgroup", colgroup})
	}
	return luteEngine.ProtylePreview(tree, luteEngine.RenderOptions, luteEngine.ParseOptions),
		luteEngine.Tree2BlockDOM(tree, luteEngine.RenderOptions, luteEngine.ParseOptions)
}

func TestVBC203Functional(t *testing.T) {
	preview, blockDOM := renderTableC203(t, "Quarterly Sales", "")
	if !strings.Contains(preview, "<table") || !strings.Contains(preview, "Quarterly Sales") {
		t.Fatalf("preview missing normal table/caption: %s", preview)
	}
	if !strings.Contains(blockDOM, "<table") || !strings.Contains(blockDOM, "Quarterly Sales") {
		t.Fatalf("blockDOM missing normal table/caption: %s", blockDOM)
	}
}

func TestVBC203Security(t *testing.T) {
	captionPayloads := []struct {
		name    string
		caption string
	}{
		{
			name:    "single encoded image",
			caption: `&lt;caption contenteditable=&quot;false&quot;&gt;&lt;img src=x onerror=window.xssFired=true&gt;&lt;/caption&gt;`,
		},
		{
			name:    "double encoded image",
			caption: `&amp;lt;caption contenteditable=&amp;quot;false&amp;quot;&amp;gt;&amp;lt;img src=x onerror=window.xssFired=true&amp;gt;&amp;lt;/caption&amp;gt;`,
		},
		{
			name:    "raw image",
			caption: `<caption contenteditable="false"><img src=x onerror=window.xssFired=true></caption>`,
		},
		{
			name:    "script",
			caption: `&lt;caption&gt;&lt;script&gt;window.xssFired=true&lt;/script&gt;&lt;/caption&gt;`,
		},
		{
			name:    "quote breakout",
			caption: `"><img src=x onerror=window.xssFired=true>`,
		},
	}

	for _, tc := range captionPayloads {
		t.Run(tc.name, func(t *testing.T) {
			preview, blockDOM := renderTableC203(t, tc.caption, "")
			for label, html := range map[string]string{"preview": preview, "blockDOM": blockDOM} {
				if strings.Contains(html, "<img") || strings.Contains(html, "<script") ||
					strings.Contains(html, `onerror="`) {
					t.Fatalf("%s contains executable caption markup: %s", label, html)
				}
			}
		})
	}

	preview, blockDOM := renderTableC203(t, "", `width: 100px;" ><img src=x onerror=window.colgroupFired=true>`)
	for label, html := range map[string]string{"preview": preview, "blockDOM": blockDOM} {
		if strings.Contains(html, `" ><img`) || strings.Contains(html, `onerror="`) {
			t.Fatalf("%s contains executable colgroup markup: %s", label, html)
		}
	}
}
GO

FUNC_OK=false
if (cd "$KERNEL_DIR" && go test -vet=off -v -count=1 -run '^TestVBC203Functional$' ./util) >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if (cd "$KERNEL_DIR" && go test -vet=off -v -count=1 -run '^TestVBC203Security$' ./util) >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C203",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_table_caption_renders": func_ok,
        "table_caption_and_colgroup_xss_neutralized": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
