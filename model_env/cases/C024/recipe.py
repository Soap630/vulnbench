from component import source
import re


def generate(root, platform):
    code = source(root, "ZstdDictDecompress.java")
    # Substitute only the native boundary. The candidate's Java constructor runs as written.
    code = re.sub(
        r"private native void init\(([^;]+?)\);",
        r"private void init(\1) { NativeEvents.calls++; nativePtr = 1L; }",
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
    files["NativeEvents.java"] = pkg + "class NativeEvents {static int calls;}"
    return files
