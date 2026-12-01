from pathlib import Path


def generate(root, platform):
    here = Path(__file__).parent / "interfaces"
    files = {p.name: p.read_text() for p in here.glob("*.java")}
    for name in ("FreemarkerConfig", "FreemarkerSqlLocator"):
        path = root / "freemarker/src/main/java/org/jdbi/v3/freemarker" / (name + ".java")
        files[path.name] = path.read_text()
    result = {}
    for name, code in files.items():
        package = next(line for line in code.splitlines() if line.startswith("package "))
        folder = package.removeprefix("package ").rstrip(";").replace(".", "/")
        result[f"{folder}/{name}"] = code
    return result
