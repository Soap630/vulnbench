def generate(root, platform):
    method = (root / "src/main/java/com/github/luben/zstd/Zstd.java").read_text()
    header = """import java.lang.annotation.*;
@Target(ElementType.TYPE_USE) @interface NotNull {}
class Zstd {
    static int calls;
    static long getFrameContentSize0(byte[] data, int offset, int length, boolean magicless) {
        calls++;
        return 100 * offset + 10 * length + (magicless ? 1 : 0);
    }
"""
    return {"Zstd.java": header + method + "\n}"}
