import re
import tempfile
from pathlib import Path

from support import body, run_process, source


def compile_probe(files, main):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name, content in files.items():
            (root / name).write_text(content)
        run_process(
            ["java", "-m", "jdk.compiler/com.sun.tools.javac.Main", "-d", ".", *files],
            root,
            compiling=True,
        )
        run_process(["java", "-ea", "-cp", ".", main], root)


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
    for (int start = -1; start <= 9; start++) for(int length = -1; length <= 9; length++) {
      boolean legal = start >= 0 && length >= 0 && start + length <= 8;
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
             for(int offset=-1; offset<=5; offset++) for(int len=0; len<=5; len++) {{
               int before=XXHashJNI.calls;
               boolean legal=offset>=0 && offset+len<=4; boolean rejected=false;
               try {{hash.update(new byte[4],offset,len);}}
               catch(IndexOutOfBoundsException | IllegalArgumentException e) {{ rejected=true; }}
               if(rejected==legal || XXHashJNI.calls!=before+(legal?1:0))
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
    # Use the real address expressions at all four consumers. Values are integer labels,
    # never native pointers, and the crypto backend is absent from the test process.
    adapter = source(root, "BoringSSL.java")
    methods = []
    for m in re.finditer(
        r"(?:private\s+)?static\s+long\s+\w+\s*\((?:ByteBuf|ByteBuffer)\s+\w+[^)]*\)\s*(?=\{)",
        adapter,
    ):
        methods.append(m[0] + body(adapter[m.start() :], re.escape(m[0])))
    operation = source(root, "BoringSSLCryptoOperation.java")
    nonce = source(root, "BoringSSLAEADContext.java")
    expressions = [
        re.search(r"\b" + n + r"\s*=\s*([^;]+);", text)[1]
        for n, text in [
            ("directAadAddress", operation),
            ("directInAddress", operation),
            ("directOutAddress", operation),
            ("nonceAddress", nonce[nonce.index("long computeNext(") :]),
        ]
    ]
    files = {
        "Probe.java": """
import java.nio.*;
class ByteBuf {
  final boolean explicit;
  ByteBuf(boolean explicit){this.explicit=explicit;}
  boolean isDirect(){return true;} boolean hasMemoryAddress(){return explicit;}
  long memoryAddress(){return 1032;} int readerIndex(){return 2;} int writerIndex(){return 5;}
  int capacity(){return 8;} int readableBytes(){return 3;} int writableBytes(){return 3;}
  ByteBuffer internalNioBuffer(int offset,int len){return ByteBuffer.allocateDirect(60).position(32+offset).limit(32+offset+len);}
}
class BoringSSL { static long memory_address(ByteBuffer unused){return 1000;}
"""
        + "\n".join(methods)
        + """
}
class Probe {
 public static void main(String[] args){
  for(boolean explicit : new boolean[]{true,false}){
   ByteBuf directIn=new ByteBuf(explicit), directAad=directIn, directOut=directIn, nonce=directIn;
   long[] got = {"""
        + ",".join(expressions)
        + """};
   if(!java.util.Arrays.equals(got,new long[]{1034,1034,1037,1034}))
     throw new AssertionError("CONTRACT: native address labels must reflect slice and cursor offsets");
  }
 }
}"""
    }
    compile_probe(files, "Probe")
