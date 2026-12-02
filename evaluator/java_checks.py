import re
import tempfile
from pathlib import Path

from support import adapter, run_process, source


def compile_probe(files, main):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        package, _, simple = main.rpartition(".")
        declaration = f"package {package};" if package else ""
        files = {**files, "BenchmarkCompletion.java": declaration + """
class BenchmarkCompletion {
    public static void main(String[] args) throws Exception {
        MAIN.main(args);
        java.nio.file.Files.writeString(java.nio.file.Path.of(System.getenv("VULNBENCH_RESULT")), "complete");
    }
}
""".replace("MAIN.main", simple + ".main")}
        for name, content in files.items():
            (root / name).write_text(content)
        run_process(
            ["java", "-m", "jdk.compiler/com.sun.tools.javac.Main", "-d", ".", *files],
            root,
            compiling=True,
        )
        run_process(["java", "-ea", "-cp", ".", (package + "." if package else "") + "BenchmarkCompletion"], root)


def process_arguments(root):
    pkg = "package com.zaxxer.nuprocess;\n"
    args = "(java.util.List<String> args,String[] env,NuProcessHandler listener,java.nio.file.Path cwd)"
    create = "NuProcess createProcess" + args
    run = "void runProcess" + args
    files = {"NuProcessBuilder.java": source(root, "NuProcessBuilder.java")}
    for name in ["NuProcessHandler", "NuProcess"]:
        files[name + ".java"] = pkg + "public interface " + name + "{}"
    files["NuProcessFactory.java"] = (
        pkg + "public interface NuProcessFactory {" + create + ";" + run + ";}"
    )
    files["LinProcessFactory.java"] = (
        "package com.zaxxer.nuprocess.linux; import com.zaxxer.nuprocess.*;"
        + (
            "public class LinProcessFactory implements NuProcessFactory { public static int calls;"
            "public " + create + "{calls++;return null;} public " + run + "{calls++;}}"
        )
    )
    files["Probe.java"] = (
        pkg
        + """
import com.zaxxer.nuprocess.linux.LinProcessFactory;
class Probe {
  public static void main(String[] args) {
    for (boolean sync : new boolean[]{true, false}) {
      for (String arg : new String[]{"June report", "A" + (char)0 + "B"}) {
        boolean valid = arg.indexOf(0) < 0;
        int before = LinProcessFactory.calls;
        boolean rejected = false;
        try {
          var builder = new NuProcessBuilder("fixture", arg);
          builder.setProcessListener(new NuProcessHandler(){});
          if(sync) builder.run(); else builder.start();
        } catch (IllegalArgumentException e) { rejected = true; }
        if (rejected == valid || LinProcessFactory.calls != before + (valid ? 1 : 0))
          throw new AssertionError("CONTRACT: arguments must be representable before dispatch");
      }
    }
  }
}"""
    )
    compile_probe(files, "com.zaxxer.nuprocess.Probe")


def dictionary(root):
    code = source(root, "ZstdDictDecompress.java")
    # Substitute only the native boundary. The candidate's Java constructor runs as written.
    code = re.sub(
        r"private native void init\(([^;]+?)\);",
        r"private void init(\1) { Probe.calls++; nativePtr = 1L; }",
        code,
    )
    pkg = "package com.github.luben.zstd;\n"
    files = {
        "ZstdDictDecompress.java": code,
        "Native.java": "package com.github.luben.zstd.util; public class Native {public static void load(){}}",
        "SharedDictBase.java": pkg
        + "abstract class SharedDictBase {void storeFence(){} abstract void doClose();}",
    }
    for name in ["NotNull", "Nullable"]:
        files[name + ".java"] = (
            "package org.jetbrains.annotations; import java.lang.annotation.*;"
            "@Target({ElementType.TYPE_USE,ElementType.METHOD}) public @interface "
            + name
            + "{}"
        )
    files["Probe.java"] = (
        pkg
        + """
class Probe {
  static int calls;
  public static void main(String[] args) {
    int[] values = {-1,0,1,2,3,4,5,6,7,8,9,Integer.MAX_VALUE};
    for (int start : values) for (int length : values) {
      boolean legal = start >= 0 && length >= 0 && (long)start + length <= 8;
      int before = calls;
      boolean rejected = false;
      try { new ZstdDictDecompress(new byte[8],start,length); }
      catch(IllegalArgumentException | IndexOutOfBoundsException e) { rejected=true; }
      if(rejected == legal || calls != before + (legal ? 1 : 0))
        throw new AssertionError("CONTRACT: slice validation must precede native construction");
    }
  }
}"""
    )
    compile_probe(files, "com.github.luben.zstd.Probe")


def streaming_hash(root):
    pkg = "package net.jpountz.xxhash;\n"
    files = {
        name: source(root, name) for name in ["SafeUtils.java", "ByteBufferUtils.java"]
    }
    files["Utils.java"] = (
        "package net.jpountz.util; class Utils {static final java.nio.ByteOrder "
        "NATIVE_BYTE_ORDER=java.nio.ByteOrder.nativeOrder();}"
    )
    jni = []
    probe = []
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
        probe.append(f"""
          {{ var hash = new {name}JNI(0);
             int[] values = {{-1,0,1,2,3,4,5,Integer.MAX_VALUE}};
             for(int offset : values) for(int len : values) {{
               int before=XXHashJNI.calls;
               boolean legal=offset>=0 && len>=0 && (long)offset+len<=4; boolean rejected=false;
               try {{hash.update(new byte[4],offset,len);}}
               catch(IndexOutOfBoundsException | IllegalArgumentException e) {{ rejected=true; }}
               boolean bufferRejected = false;
               try {{net.jpountz.util.ByteBufferUtils.checkRange(java.nio.ByteBuffer.allocate(4),offset,len);}}
               catch(IndexOutOfBoundsException | IllegalArgumentException e) {{ bufferRejected=true; }}
               if(rejected==legal || bufferRejected==legal || XXHashJNI.calls!=before+(legal?1:0))
                 throw new AssertionError("CONTRACT: streaming slice crossed the JNI boundary incorrectly");
             }}
          }}""")
    files["XXHashJNI.java"] = (
        pkg + "class XXHashJNI {static int calls;" + "\n".join(jni) + "}"
    )
    files["Probe.java"] = (
        pkg
        + "class Probe {public static void main(String[] a){"
        + "\n".join(probe)
        + "}}"
    )
    compile_probe(files, "net.jpountz.xxhash.Probe")


def pooled_buffers(root):
    files = adapter("C014").generate(root, "")
    files["Probe.java"] = """
class Probe {
    public static void main(String[] args) {
        for (boolean explicit : new boolean[]{true, false}) {
            var aad = new ByteBuf(1000, 32, 2, 5, 8, explicit);
            var in = new ByteBuf(2000, 16, 1, 6, 9, explicit);
            var out = new ByteBuf(3000, 8, 0, 3, 12, explicit);
            var nonce = new ByteBuf(4000, 24, 3, 4, 16, explicit);
            long[] labels = Buffers.labels(aad, in, out, nonce);
            if (!java.util.Arrays.equals(labels, new long[]{1034,2017,3011,4027}))
                throw new AssertionError("CONTRACT: addresses must include slice and cursor offsets");
        }
    }
}"""
    compile_probe(files, "Probe")
