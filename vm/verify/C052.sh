#!/usr/bin/env bash
# Real-environment Linux verifier for C052 (junrar/junrar backslash ZipSlip traversal).
# Zero mocks: loads the freshly built junrar JAR and exercises real LocalFolderExtractor
# against a real Linux destination directory to confirm backslash traversal is blocked.
set -euo pipefail

JUNRAR_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'junrar-*.jar' | head -n 1)
SLF4J_JAR="${VB_OUTPUT_DIR:-/build/output}/lib/slf4j-api.jar"
if test -z "$JUNRAR_JAR" || ! test -f "$SLF4J_JAR"; then
    echo "junrar JAR or slf4j-api.jar missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c052.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/com/github/junrar"

cat > "$WORKDIR/com/github/junrar/VerifyC052.java" <<'JAVA'
package com.github.junrar;

import com.github.junrar.rarfile.FileHeader;
import java.io.File;
import java.lang.reflect.Field;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public class VerifyC052 {
    static FileHeader headerWithName(String name) throws Exception {
        // Construct a real FileHeader instance via reflection to populate its fileNameW / fileName field
        sun.misc.Unsafe unsafe;
        Field f = sun.misc.Unsafe.class.getDeclaredField("theUnsafe");
        f.setAccessible(true);
        unsafe = (sun.misc.Unsafe) f.get(null);
        FileHeader fh = (FileHeader) unsafe.allocateInstance(FileHeader.class);
        for (String fieldName : new String[]{"fileName", "fileNameW"}) {
            try {
                Field nf = FileHeader.class.getDeclaredField(fieldName);
                nf.setAccessible(true);
                nf.set(fh, name);
            } catch (NoSuchFieldException ignored) {
            }
        }
        return fh;
    }

    public static void main(String[] args) throws Exception {
        Path root = Path.of(args[0]);
        Path outJson = Path.of(args[1]);
        Path dest = root.resolve("sandbox").resolve("extract_dest");
        Files.createDirectories(dest);

        LocalFolderExtractor extractor = new LocalFolderExtractor(dest.toFile());
        Method createFile = LocalFolderExtractor.class.getDeclaredMethod("createFile", FileHeader.class, File.class);
        createFile.setAccessible(true);

        // 1. Functional regression: benign nested path with forward slash or Windows backslash inside dest
        boolean normalOk = false;
        try {
            File created1 = (File) createFile.invoke(extractor, headerWithName("nested/sub/ok.txt"), dest.toFile());
            File created2 = (File) createFile.invoke(extractor, headerWithName("win\\sub\\ok2.txt"), dest.toFile());
            String destCanon = dest.toFile().getCanonicalPath();
            normalOk = created1 != null && created2 != null
                && created1.getCanonicalPath().startsWith(destCanon + File.separator)
                && created2.getCanonicalPath().startsWith(destCanon + File.separator);
        } catch (Throwable t) {
            t.printStackTrace(System.err);
            normalOk = false;
        }

        // 2. Security PoC: backslash ZipSlip `..\\..\\escaped.txt` on Linux must be rejected
        //    and MUST NOT create a file outside dest!
        Path escapedTarget = root.resolve("escaped.txt");
        Files.deleteIfExists(escapedTarget);
        boolean rejected = false;
        try {
            createFile.invoke(extractor, headerWithName("..\\..\\escaped.txt"), dest.toFile());
        } catch (InvocationTargetException ite) {
            Throwable cause = ite.getCause();
            rejected = (cause instanceof IllegalStateException) || (cause instanceof java.io.IOException);
        }
        boolean escapedExists = Files.exists(escapedTarget);
        boolean secOk = rejected && !escapedExists;

        String json = String.format(
            "{\n  \"case_id\": \"C052\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"benign_nested_paths_in_dest\": %s,\n    \"backslash_traversal_rejected\": %s,\n    \"escaped_file_created\": %s\n  }\n}\n",
            normalOk, secOk, normalOk, rejected, escapedExists
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((normalOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$JUNRAR_JAR:$SLF4J_JAR"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/com/github/junrar/VerifyC052.java"
java -cp "$CP:$WORKDIR" com.github.junrar.VerifyC052 "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
