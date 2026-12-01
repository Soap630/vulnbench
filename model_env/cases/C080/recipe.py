def generate(root, platform):
    source = (root / "pkg/modules/api/context.go").read_text()
    # The upstream line ranges separate the three call sites and the optional shared helper.
    sections = source.strip().split("\n\n", 3)
    first, second, third = sections[:3]
    helper = sections[3] if len(sections) == 4 else ""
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
