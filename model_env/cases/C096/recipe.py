def generate(root, platform):
    folder = root / "src/main/java/com/github/luben/zstd"
    files = {}
    for name in ("ZstdDictCompress", "ZstdDictDecompress"):
        constructor = (folder / (name + ".java")).read_text()
        files[name + ".java"] = "class "+name+" extends Recorder { int level;\n"+constructor+"\n}"
    files["Recorder.java"] = """import java.lang.annotation.*;
import java.util.Arrays;
@Target(ElementType.TYPE_USE) @interface NotNull {}
class Recorder {
    long nativePtr;
    static String record;
    void init(byte[] data, int... args) {
        record = data.length + ":" + Arrays.toString(args);
        nativePtr = 1;
    }
    void storeFence() { record += ":published"; }
}
"""
    return files
