from pathlib import Path


def generate(root, platform):
    dev = Path(__file__).parent
    files = {"go.mod": "module fixture.local/render\n\ngo 1.20\n"}
    files["packages.go"] = """package main
import (
    _ "fixture.local/render/config"
    _ "fixture.local/render/open"
)
"""
    for name in ("config", "open"):
        for path in (root / "pkg" / name).glob("*.go"):
            text = path.read_text()
            for src, target in (("os/exec", "legacy"), ("golang.org/x/sys/execabs", "absolute"),
                                ("os", "os"), ("runtime", "runtime")):
                text = text.replace(f'"{src}"', f'"fixture.local/render/{target}"')
            files[f"{name}/{path.name}"] = text

    files["config/host.go"] = "package config\ntype Config struct { ProfilesFile string }\n"
    files["runtime/host.go"] = f'package runtime\nvar GOOS = "{platform}"\n'
    files["os/host.go"] = """package os
var Stdin, Stdout = 1, 2
var Editor string
func Getenv(name string) string { if name == "EDITOR" { return Editor }; return "" }
"""
    files["record/host.go"] = (dev / "record.go").read_text()
    for provider, name in (("absolute", "execabs"), ("legacy", "exec")):
        files[f"{provider}/host.go"] = f'''package {name}
import "fixture.local/render/record"
func Command(name string, args ...string) *record.Cmd {{
    return record.New("{provider}", name, args)
}}
'''
    return files
