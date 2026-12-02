def generate(root, platform):
    conversion = (root / "http/raw.go").read_text()
    component = '''package main
import ("errors"; "fmt"; gopath "path"; "path/filepath"; "strings")
var _ = errors.New
var _ = fmt.Errorf
var _ = gopath.Clean
func member(path, commonPath string) (*string, error) {
''' + conversion + "\nreturn &nameInArchive, nil\n}\n"
    return {"go.mod": "module fixture.local/member\n\ngo 1.20\n", "component.go": component}
