from component import source


def generate(root, platform):
    pkg = "package net.jpountz.xxhash;\n"
    files = {
        name: source(root, name) for name in ["SafeUtils.java", "ByteBufferUtils.java"]
    }
    files["Utils.java"] = (
        "package net.jpountz.util; class Utils {static final java.nio.ByteOrder "
        "NATIVE_BYTE_ORDER=java.nio.ByteOrder.nativeOrder();}"
    )
    jni = []
    for bits, typ in [(32, "int"), (64, "long")]:
        name = "StreamingXXHash" + str(bits)
        files[name + "JNI.java"] = source(root, name + "JNI.java")
        files[name + ".java"] = (
            pkg
            + f"""abstract class {name} {{
          {typ} seed; {name}({typ} s){{seed=s;}}
          interface Factory {{{name} newStreamingHash({typ} seed);}}
          public abstract void update(byte[] b,int o,int l);
          public abstract void reset(); public abstract {typ} getValue(); public void close(){{}}
        }}"""
        )
        jni.append(f"""static long XXH{bits}_init({typ} s){{return 1;}}
              static {typ} XXH{bits}_digest(long s){{return 0;}}
              static void XXH{bits}_free(long s){{}}
              static void XXH{bits}_update(long s,byte[] b,int o,int l){{calls++;}}""")
    files["XXHashJNI.java"] = (
        pkg + "class XXHashJNI {static int calls;" + "\n".join(jni) + "}"
    )
    return files
