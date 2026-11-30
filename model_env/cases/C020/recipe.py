from component import source


def generate(root, platform):
    code = source(root, "git.go")
    start = code.index("type Repository struct")
    end = code.index("func (repo *Repository) Path()")
    part = code[start:end]
    # Bind process construction and safe executable resolution to pure recording packages.
    files = {
        "go.mod": "module probe.test\n\ngo 1.20\n",
        "main.go": 'package main\nimport ("bytes";"errors";"fmt";"os";"path/filepath";"probe.test/exec")\n'
        + part,
        "exec/stub.go": """package exec
type Error struct {Err error}; func(e *Error)Error()string{return "fixture"}
type ExitError struct {Stderr []byte};func(e *ExitError)Error()string{return "fixture"}
type Cmd struct {Dir string; Env []string; Args []string}
var Paths []string
func Command(name string,args ...string)*Cmd{Paths=append(Paths,name);return &Cmd{Args:args}}
func(c *Cmd)Output()([]byte,error){if len(Paths)==1{return []byte("work"),nil};return []byte("shallow"),nil}
""",
        "safeexec/resolver.go": """package safeexec
func LookPath(name string)(string,error){return "/tools/"+name,nil}
""",
    }
    # New helper files in a solution are eligible for grading.
    for path in (root / "git").glob("*.go"):
        if path.name == "git.go":
            continue
        helper = path.read_text().replace("package git", "package main", 1)
        files[path.name] = helper.replace(
            '"github.com/cli/safeexec"', '"probe.test/safeexec"'
        )
    return files
