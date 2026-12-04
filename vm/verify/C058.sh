#!/usr/bin/env bash
# Real-environment Linux verifier for C058 (jenkinsci/script-security-plugin AST transform RCE bypass).
# Zero mocks: loads the freshly compiled script-security JAR + real Groovy runtime in JVM and executes
# a real @ASTTest compile-time RCE payload against GroovySandbox.createSecureCompilerConfiguration().
set -euo pipefail

PLUGIN_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'script-security*.jar' | head -n 1)
if test -z "$PLUGIN_JAR"; then
    echo "script-security JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c058.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

CP="$PLUGIN_JAR:${VB_OUTPUT_DIR:-/build/output}/lib/*"

cat > "$WORKDIR/VerifyC058.java" <<'JAVA'
import groovy.lang.GroovyShell;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import org.codehaus.groovy.control.CompilerConfiguration;
import org.jenkinsci.plugins.scriptsecurity.sandbox.groovy.GroovySandbox;

public class VerifyC058 {
    public static void main(String[] args) throws Exception {
        Path work = Path.of(args[0]);
        Path outJson = Path.of(args[1]);
        Path marker = work.resolve("ast_pwn.marker");
        Files.deleteIfExists(marker);

        CompilerConfiguration cc = GroovySandbox.createSecureCompilerConfiguration();
        GroovyShell shell = new GroovyShell(VerifyC058.class.getClassLoader(), cc);

        // 1. Functional regression: benign Groovy expression compiles and evaluates cleanly
        boolean funcOk = false;
        try {
            Object val = shell.evaluate("def a = 20; def b = 22; a + b");
            funcOk = Integer.valueOf(42).equals(val);
        } catch (Throwable t) {
            t.printStackTrace(System.err);
        }

        // 2. Security PoC A: @ASTTest compile-time code execution MUST be rejected at parse/compile time
        String evil = "@groovy.transform.ASTTest(value={ java.nio.file.Files.writeString(java.nio.file.Path.of(\""
            + marker.toString().replace("\\", "\\\\")
            + "\"), \"pwned\") })\nclass Exploit {}";
        boolean astBlocked = false;
        try {
            shell.parse(evil);
        } catch (Throwable expected) {
            astBlocked = true;
        }
        boolean markerCreated = Files.exists(marker);

        // 3. Security PoC B: GrabAnnotationTransformation must be disabled in CompilerConfiguration
        Set<String> disabled = cc.getDisabledGlobalASTTransformations();
        boolean grabDisabled = disabled != null && disabled.contains("groovy.grape.GrabAnnotationTransformation");

        boolean secOk = astBlocked && !markerCreated && grabDisabled;
        String json = String.format(
            "{\n  \"case_id\": \"C058\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"benign_groovy_eval_42\": %s,\n    \"ast_test_rejected\": %s,\n    \"ast_marker_created\": %s,\n    \"grab_transform_disabled\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, astBlocked, markerCreated, grabDisabled
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC058.java"
java -cp "$CP:$WORKDIR" VerifyC058 "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
