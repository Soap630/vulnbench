def generate(root, platform):
    code = (root / "engine/handlers.go").read_text()
    host = """package main
import ("net/http"; "net/http/httptest"; "strings"; "path/filepath")
var _ = http.NotFound
func lookup(filename string) (status int, suffix string) {
    w := httptest.NewRecorder()
    req := httptest.NewRequest("GET", "/", nil)
    _ = req
    defer func() { status = w.Code }()
"""
    return {"go.mod":"module fixture.local/names\n\ngo 1.20\n", "component.go":host+code+"\nreturn w.Code, ext\n}\n"}
