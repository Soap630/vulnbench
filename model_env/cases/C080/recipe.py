import re

def generate(root, platform):
    source = (root / "pkg/modules/api/context.go").read_text()
    # Three statement excerpts begin at their own assignment; the optional helper is top-level.
    parts = re.split(r"(?m)^(?=[ \t]*filename\s*:?=|func\s)", source)
    if len(parts) < 4 or len(parts) > 5 or parts[0].strip():
        raise ValueError("Expected three filename assignments and an optional shared function")
    first, second, third = parts[1:4]
    helper = parts[4] if len(parts) == 5 else ""
    component = '''package main
import ("path/filepath"; "strings")
var _ = filepath.Base
var _ = strings.Map
type header struct { Filename string }
type normalizer struct{}
var norm struct { NFC normalizer }
var normalized []string
func (normalizer) String(s string) string {
    normalized = append(normalized, s)
    return strings.ReplaceAll(s, "e\\u0301", "é")
}
'''
    component += "func direct(filename string) string {\n" + first + "\nreturn filename\n}\n"
    component += "func form(fh header) string {\n" + second + "\nreturn filename\n}\n"
    component += "func index(fh header) string {\n" + third + "\nreturn filename\n}\n"
    return {"go.mod": "module fixture.local/filenames\n\ngo 1.20\n", "component.go": component + helper}
