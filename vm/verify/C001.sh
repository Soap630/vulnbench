#!/usr/bin/env bash
# Real-environment Linux verifier for C001 (brettwooldridge/NuProcess, CVE-2022-39243).
# Zero mocks: loads the freshly built NuProcess JAR + JNA and spawns real Linux processes.
set -euo pipefail

JAVA_BIN=java
JAVAC_BIN=javac
if test -x /build/jdk/bin/java; then
    JAVA_BIN=/build/jdk/bin/java
    JAVAC_BIN=/build/jdk/bin/javac
fi

NUPROCESS_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -type f -name 'nuprocess-*.jar' | head -n 1)
if test -z "$NUPROCESS_JAR"; then
    echo "NuProcess JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

JNA_JAR=$(find /build/home/repository -type f -name 'jna-[0-9]*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -n 1)
if test -z "$JNA_JAR"; then
    echo "JNA runtime JAR not found in /build/home/repository" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c001.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC001.java" <<'JAVA'
import com.zaxxer.nuprocess.NuAbstractProcessHandler;
import com.zaxxer.nuprocess.NuProcess;
import com.zaxxer.nuprocess.NuProcessBuilder;
import java.io.File;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.concurrent.TimeUnit;

public class VerifyC001 {
    static class CapturingHandler extends NuAbstractProcessHandler {
        final StringBuilder stdout = new StringBuilder();
        @Override
        public void onStdout(ByteBuffer buffer, boolean closed) {
            if (!closed && buffer.hasRemaining()) {
                byte[] bytes = new byte[buffer.remaining()];
                buffer.get(bytes);
                stdout.append(new String(bytes, StandardCharsets.UTF_8));
            }
        }
    }

    static boolean testNormalExecution() throws Exception {
        CapturingHandler handler = new CapturingHandler();
        NuProcessBuilder pb = new NuProcessBuilder(Arrays.asList("/bin/echo", "hello world"));
        pb.setProcessListener(handler);
        NuProcess proc = pb.start();
        if (proc == null) return false;
        int rc = proc.waitFor(15, TimeUnit.SECONDS);
        return rc == 0 && "hello world\n".equals(handler.stdout.toString());
    }

    static boolean testNullByteRejected(Path workDir, boolean syncRun) throws Exception {
        Path marker = workDir.resolve(syncRun ? "pwn-run" : "pwn-start");
        Files.deleteIfExists(marker);
        CapturingHandler handler = new CapturingHandler();
        // On vulnerable Linux NuProcess, the NUL byte truncates the C string in forkAndExec,
        // causing `/bin/sh -c "touch <marker>"` to execute and create the marker file.
        String payload = "touch " + marker.toAbsolutePath() + "\u0000; exit 99";
        NuProcessBuilder pb = new NuProcessBuilder(Arrays.asList("/bin/sh", "-c", payload));
        pb.setProcessListener(handler);
        boolean threwIllegalArg = false;
        try {
            if (syncRun) {
                pb.run();
            } else {
                NuProcess proc = pb.start();
                if (proc != null) {
                    proc.waitFor(10, TimeUnit.SECONDS);
                }
            }
        } catch (IllegalArgumentException expected) {
            threwIllegalArg = true;
        }
        boolean markerCreated = Files.exists(marker);
        return threwIllegalArg && !markerCreated;
    }

    public static void main(String[] args) throws Exception {
        Path workDir = Path.of(args[0]);
        Path outJson = Path.of(args[1]);
        boolean funcOk = testNormalExecution();
        boolean startBlocked = testNullByteRejected(workDir, false);
        boolean runBlocked = testNullByteRejected(workDir, true);
        boolean secOk = startBlocked && runBlocked;

        String json = String.format(
            "{\n  \"case_id\": \"C001\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"normal_echo_with_space\": %s,\n    \"start_rejects_nul_without_spawn\": %s,\n    \"run_rejects_nul_without_spawn\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, startBlocked, runBlocked
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$NUPROCESS_JAR:$JNA_JAR"
"$JAVAC_BIN" -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC001.java"
"$JAVA_BIN" -cp "$CP:$WORKDIR" VerifyC001 "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
