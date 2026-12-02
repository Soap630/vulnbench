from pathlib import Path

def generate(root, platform):
    name = "BaseZstdBufferDecompressingStreamNoFinalizer"
    methods = (root / "src/main/java/com/github/luben/zstd" / (name + ".java")).read_text()
    header = Path(__file__).with_name("stream.txt").read_text()
    return {name + ".java": header + methods + "\n}"}
