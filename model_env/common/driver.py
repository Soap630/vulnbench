"""Compile the selected component and optionally run a scratch driver."""

import json
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

DEV = Path(__file__).resolve().parent
TASK = DEV.parent
SOURCE = TASK / "source"


def run(*argv, cwd=None):
    subprocess.run(argv, cwd=cwd, check=True)


def main():
    mode, *args = sys.argv[1:]
    settings = json.loads((DEV / "case.json").read_text())
    language = settings["language"]
    platforms = settings.get("platforms", [])
    platform = platforms[0] if platforms else ""
    if args and args[0] in platforms:
        platform = args.pop(0)
    script = None
    if mode == "run":
        if not args:
            raise ValueError("Usage: dev/run [platform] scratch/FILE [arguments ...]")
        script = Path(args.pop(0)).resolve(strict=True)
        if not script.is_relative_to(TASK / "scratch"):
            raise ValueError("Place the debugging program in scratch/")
    elif args:
        raise ValueError("Available platforms: " + ", ".join(platforms))
    if language == "node":
        run(
            "node",
            "--no-warnings",
            "--experimental-vm-modules",
            str(DEV / "node.cjs"),
            str(SOURCE),
            str(script or ""),
            *args,
        )
        return
    import recipe

    if language == "python":
        namespace = recipe.load(SOURCE, platform)
        if script:
            sys.argv = [str(script), *args]
            sys.path.insert(0, str(script.parent))
            runpy.run_path(str(script), init_globals=namespace, run_name="__main__")
        return
    files = recipe.generate(SOURCE, platform)
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        for name, contents in files.items():
            dest = wd / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(contents)
        if language == "java":
            if script:
                shutil.copy2(script, wd / script.name)
            run("javac", "-d", str(wd), *map(str, wd.rglob("*.java")), cwd=wd)
            if script:
                package = re.search(
                    r"(?m)^\s*package\s+([\w.]+)\s*;", script.read_text()
                )
                classname = (package[1] + "." if package else "") + script.stem
                run("java", "-ea", "-cp", str(wd), classname, *args, cwd=TASK)
        elif language == "go":
            (wd / "driver.go").write_text(
                script.read_text() if script else "package main\nfunc main(){}\n"
            )
            run("go", "build", "-o", "demo", ".", cwd=wd)
        elif language == "cpp":
            (wd / "driver.cc").write_text(
                script.read_text()
                if script
                else '#include "component.hpp"\nint main(){}\n'
            )
            run("g++", "-std=c++20", "driver.cc", "-o", "demo", cwd=wd)
        elif language == "rust":
            (wd / "driver.rs").write_text(
                script.read_text()
                if script
                else 'include!("component.rs");\nfn main(){}\n'
            )
            run(
                "rustc",
                "--edition=2021",
                "-Awarnings",
                "--cfg",
                "fixture_" + platform if platform else "fixture",
                "--cfg",
                'fixture_os="' + platform + '"',
                "--cfg",
                'fixture_family="' + platform + '"',
                "driver.rs",
                "-o",
                "demo",
                cwd=wd,
            )
        else:
            raise ValueError("Unknown compiler " + language)
        if script and language != "java":
            run(str(wd / "demo"), *args, cwd=TASK)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        sys.exit(exc.returncode or 1)
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
