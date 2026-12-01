"""Compile the entire git package with recording commands and offline dependencies."""

import re


def generate(root, platform, *, record_commands=True):
    files = {
        "go.mod": "module probe.test\n\ngo 1.20\n",
        "counts/counts.go": """package counts
type Count32 uint32
func NewCount32(n uint64) Count32 { return Count32(n) }
""",
        "exec/stub.go": """package exec
import real "os/exec"

type Error = real.Error
type ExitError = real.ExitError
type Cmd struct { *real.Cmd }
var LookPath = real.LookPath
var ErrDot = real.ErrDot
var Paths []string
func Command(name string, args ...string) *Cmd {
    Paths = append(Paths, name)
    return &Cmd{&real.Cmd{Path:name, Args:append([]string{name}, args...)}}
}
func (c *Cmd) Output() ([]byte, error) {
    if len(Paths) == 1 { return []byte("work"), nil }
    return []byte("shallow"), nil
}
""",
        "safeexec/resolver.go": """package safeexec
import "os/exec"
func LookPath(name string) (string, error) { return exec.LookPath(name) }
""",
    }
    imports = {
        "github.com/cli/safeexec": "safeexec",
        "github.com/github/git-sizer/counts": "counts",
    }
    if record_commands:
        imports["os/exec"] = "exec"
    else:
        del files["exec/stub.go"]
    for path in (root / "git").glob("*.go"):
        text = re.sub(
            r"(?m)^package\s+git\b", "package main", path.read_text(), count=1
        )
        for src, dest in imports.items():
            text = text.replace(f'"{src}"', f'"probe.test/{dest}"')
        files[path.name] = text
    return files
