def generate(root, platform):
    runner = (root / "subprocess/subprocess_windows.go").read_text()
    consumer = (root / "commands/path_windows.go").read_text()
    prefix = """package sp
import (
    "errors"
    "fixture.local/git/syscall"
)
type Cmd struct {Path string; SysProcAttr *syscall.SysProcAttr; Env []string}
var Available bool
var Lookups int
var exec = struct{Command func(string,...string)*Cmd}{func(name string,args ...string)*Cmd{return &Cmd{Path:name}}}
func LookPath(name string)(string,error){
    Lookups++
    if !Available {return "",errors.New("no such fixture program")}
    return "C:/Tools/usr/bin/"+name+".exe",nil
}
func newCmd(cmd *Cmd)*Cmd{return cmd}
func fetchEnvironment() []string{return []string{"LANG=C"}}
"""
    head = """package main
import (
    "path/filepath"
    "regexp"
    "strings"
    "sync"
    subprocess "fixture.local/git/sp"
)
var winBashRe *regexp.Regexp
var winBashMu sync.Mutex
var winBashPrefix string
"""
    return {"go.mod":"module fixture.local/git\n\ngo 1.20\n", "sp/runner.go":prefix+runner,
            "syscall/types.go":"package syscall\ntype SysProcAttr struct{HideWindow bool}\n",
            "component.go":head+consumer}
