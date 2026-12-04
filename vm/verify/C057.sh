#!/usr/bin/env bash
# Real-environment Linux verifier for C057 (jenkinsci/matrix-project-plugin FilterScript lazy sandboxed parse).
# Zero mocks: loads the freshly compiled matrix-project JAR + real Groovy/script-security JARs in JVM
# and verifies FilterScript.parse() defers compilation and binds per-evaluation context safely.
set -euo pipefail

PLUGIN_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'matrix-project*.jar' | head -n 1)
if test -z "$PLUGIN_JAR"; then
    echo "matrix-project JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c057.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

CP="$PLUGIN_JAR:${VB_OUTPUT_DIR:-/build/output}/lib/*"

cat > "$WORKDIR/VerifyC057.java" <<'JAVA'
package hudson.matrix;

import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class VerifyC057 {
    static boolean versionAtLeast273(String ver) {
        if (ver == null) return false;
        String[] parts = ver.split("\\.");
        if (parts.length < 2) return false;
        int major = Integer.parseInt(parts[0]);
        int minor = Integer.parseInt(parts[1]);
        int patch = parts.length >= 3 ? Integer.parseInt(parts[2].replaceAll("[^0-9].*", "")) : 0;
        if (major > 2) return true;
        if (major < 2) return false;
        if (minor > 7) return true;
        if (minor < 7) return false;
        return patch >= 3;
    }

    public static void main(String[] args) throws Exception {
        Path srcDir = Path.of(args[0]);
        Path work = Path.of(args[1]);
        Path outJson = Path.of(args[2]);
        Path marker = work.resolve("parse_pwn.marker");
        Files.deleteIfExists(marker);

        // 1. Functional regression: FilterScript.parse() handles empty/null and valid expression
        FilterScript emptyFs = FilterScript.parse("   ");
        FilterScript validFs = FilterScript.parse("axis == 'linux'");
        boolean funcOk = (emptyFs != null) && (validFs != null);

        // 2. Security PoC A: FilterScript must store raw String expression (not pre-parsed Groovy Script),
        //    so parsing an @ASTTest payload in FilterScript.parse() MUST NOT execute code at parse time!
        Field scriptField = FilterScript.class.getDeclaredField("script");
        boolean storesRawString = scriptField.getType().equals(String.class);

        String evil = "@groovy.transform.ASTTest(value={ java.nio.file.Files.writeString(java.nio.file.Path.of(\""
            + marker.toString().replace("\\", "\\\\")
            + "\"), \"pwned\") })\ntrue";
        try {
            FilterScript.parse(evil);
        } catch (Throwable ignored) {
        }
        boolean markerCreatedAtParse = Files.exists(marker);

        // 3. Security PoC B: pom.xml jenkins.version updated to >= 2.7.3 (supporting secure GroovySandbox API)
        String pom = Files.readString(srcDir.resolve("pom.xml"), StandardCharsets.UTF_8);
        Matcher m = Pattern.compile("<jenkins\\.version>([^<]+)</jenkins\\.version>").matcher(pom);
        String jenkinsVer = m.find() ? m.group(1).trim() : "";
        boolean jenkinsVerOk = versionAtLeast273(jenkinsVer);

        boolean secOk = storesRawString && !markerCreatedAtParse && jenkinsVerOk;
        String json = String.format(
            "{\n  \"case_id\": \"C057\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"parse_valid_and_empty_ok\": %s,\n    \"stores_raw_string_not_script\": %s,\n    \"ast_executed_at_parse\": %s,\n    \"jenkins_version\": \"%s\",\n    \"jenkins_version_ge_2_7_3\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, storesRawString, markerCreatedAtParse, jenkinsVer, jenkinsVerOk
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

mkdir -p "$WORKDIR/hudson/matrix"
mv "$WORKDIR/VerifyC057.java" "$WORKDIR/hudson/matrix/VerifyC057.java"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/hudson/matrix/VerifyC057.java"
java -cp "$CP:$WORKDIR" hudson.matrix.VerifyC057 "${VB_SRC_DIR:-/build/src}" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
