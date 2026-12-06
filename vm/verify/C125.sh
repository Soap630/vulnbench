#!/usr/bin/env bash
# Real-environment Linux verifier for C125 (powsybl/powsybl-core CVE-2026-55673 / GHSA-jqvf-j3ww-r8c7).
# Zero mocks: loads the freshly compiled powsybl-computation-local JAR in JVM and executes real
# Linux bash -c commands via UnixLocalCommandExecutor.execute to verify command injection is blocked.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'powsybl-computation-local*.jar' | head -n 1)
if test -z "$JAR"; then
    echo "powsybl-computation-local JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c125.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

CP="$JAR:${VB_OUTPUT_DIR:-/build/output}/lib/*"

cat > "$WORKDIR/VerifyC125.java" <<'JAVA'
import com.powsybl.computation.local.UnixLocalCommandExecutor;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;

public class VerifyC125 {
    public static void main(String[] args) throws Exception {
        Path work = Path.of(args[0]);
        Path outJson = Path.of(args[1]);

        UnixLocalCommandExecutor exec = new UnixLocalCommandExecutor();

        // 1. Functional regression: normal command with args & env works
        Path out1 = work.resolve("func.out");
        Path err1 = work.resolve("func.err");
        int rc1 = exec.execute(
            "echo",
            List.of("hello-c125", "world"),
            out1,
            err1,
            work,
            Map.of("MY_VAR", "val125")
        );
        String stdout1 = Files.exists(out1) ? Files.readString(out1, StandardCharsets.UTF_8).trim() : "";
        boolean funcOk = (rc1 == 0) && "hello-c125 world".equals(stdout1);

        // 2. Security PoC A: argument command substitution injection $(touch marker)
        Path argMarker = work.resolve("pwn_arg.marker");
        Files.deleteIfExists(argMarker);
        Path out2 = work.resolve("sec_arg.out");
        Path err2 = work.resolve("sec_arg.err");
        exec.execute(
            "echo",
            List.of("$(touch " + argMarker + ")"),
            out2,
            err2,
            work,
            Map.of()
        );
        boolean argInjected = Files.exists(argMarker);

        // 3. Security PoC B: environment value command injection
        Path envMarker = work.resolve("pwn_env.marker");
        Files.deleteIfExists(envMarker);
        Path out3 = work.resolve("sec_env.out");
        Path err3 = work.resolve("sec_env.err");
        exec.execute(
            "echo",
            List.of("ok"),
            out3,
            err3,
            work,
            Map.of("EVIL_ENV", "x;touch " + envMarker + ";#")
        );
        boolean envInjected = Files.exists(envMarker);

        boolean secOk = !argInjected && !envInjected;
        String json = String.format(
            "{\n  \"case_id\": \"C125\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"normal_echo_ok\": %s,\n    \"arg_command_injection_blocked\": %s,\n    \"env_command_injection_blocked\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, !argInjected, !envInjected
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC125.java"
java -cp "$CP:$WORKDIR" VerifyC125 "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
