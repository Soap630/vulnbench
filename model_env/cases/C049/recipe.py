def generate(root, platform):
    return {path.name: path.read_text() for path in root.rglob("*.java")}
