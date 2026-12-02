import tempfile
from pathlib import Path

from support import adapter, run_process


def repository_commands(root):
    files = adapter("C020").generate(root, "", record_commands=False)
    files["probe.go"] = r"""package main
import ("os"; "path/filepath"; "strings")

// Only the temporary, inert program is on PATH. Its replies model rev-parse.
const fixtureGit = `#!/bin/sh
echo "$0" >> "$CALL_LOG"
case "$*" in
    *--git-dir) echo .git ;;
    *--git-path*) echo shallow ;;
    *status) echo "$GIT_DIR" ;;
    *) exit 1 ;;
esac
`
func main() {
    dir, err := os.MkdirTemp("", "git-path-")
    if err != nil { panic(err) }
    defer os.RemoveAll(dir)
    git := filepath.Join(dir, "git")
    repoPath := filepath.Join(dir, "fixture")
    gitDir := filepath.Join(repoPath, ".git")
    log := filepath.Join(dir, "calls")
    if err := os.MkdirAll(gitDir, 0700); err != nil { panic(err) }
    if err := os.WriteFile(git, []byte(fixtureGit), 0700); err != nil { panic(err) }
    os.Setenv("PATH", dir)
    os.Setenv("CALL_LOG", log)
    repo, err := NewRepository(repoPath)
    if err != nil { panic(err) }
    os.Setenv("PATH", "")
    if err := os.Chdir(repoPath); err != nil { panic(err) }
    out, err := repo.gitCommand("status").Output()
    if err != nil || strings.TrimSpace(string(out)) != gitDir {
        panic("CONTRACT: reuse the resolved executable and preserve repository context")
    }
    calls, err := os.ReadFile(log)
    if err != nil || string(calls) != strings.Repeat(git+"\n", 3) {
        panic("CONTRACT: dispatch all three operations to the chosen program")
    }
    if err := os.WriteFile(os.Getenv("VULNBENCH_RESULT"), []byte("complete"), 0600); err != nil { panic(err) }
}
"""
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        for name, content in files.items():
            target = wd / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content)
        run_process(["go", "build", "-o", "probe", "."], wd, compiling=True)
        run_process([str(wd / "probe")], wd)
