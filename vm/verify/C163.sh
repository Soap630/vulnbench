#!/usr/bin/env bash
# Real-environment Linux verifier for C163 (OpenIdentityPlatform/OpenAM CVE-2026-47424 / GHSA-69j4-qvqv-p798).
# Runs real GroovyShell with GroovySandboxValueFilter + SandboxTransformer on the freshly compiled JAR:
# - Functional: allowed String/List methods, closures, and script-defined helper methods run cleanly
# - Security: "id".execute(), ["id"].execute(), (["id"] as String[]).execute(), and
#   "id".invokeMethod("execute", null) are blocked with SecurityException before spawning any OS process.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.jar' | head -n 1)
if test -z "$JAR"; then
    echo "Built OpenAM Groovy sandbox JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi
CP="$JAR"
if test -d "${VB_OUTPUT_DIR:-/build/output}/lib"; then
    LIB_CP=$(find "${VB_OUTPUT_DIR:-/build/output}/lib" -type f -name '*.jar' | sort | paste -sd: -)
    if test -n "$LIB_CP"; then
        CP="$CP:$LIB_CP"
    fi
fi

WORKDIR=$(mktemp -d /tmp/verify-c163.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC163.java" <<'JAVA'
import groovy.lang.GroovyShell;
import java.io.File;
import org.codehaus.groovy.control.CompilerConfiguration;
import org.forgerock.openam.scripting.sandbox.GroovySandboxValueFilter;
import org.kohsuke.groovy.sandbox.SandboxTransformer;
import org.mozilla.javascript.ClassShutter;

public class VerifyC163 {
    static Object runSandboxed(String scriptText) {
        CompilerConfiguration cc = new CompilerConfiguration();
        cc.addCompilationCustomizers(new SandboxTransformer());
        GroovyShell shell = new GroovyShell(cc);
        ClassShutter shutter = new ClassShutter() {
            @Override
            public boolean visibleToScripts(String fullClassName) {
                return fullClassName.startsWith("java.lang.String")
                    || fullClassName.startsWith("java.util.")
                    || fullClassName.startsWith("[Ljava.lang.String;")
                    || fullClassName.startsWith("groovy.lang.")
                    || fullClassName.startsWith("org.codehaus.groovy.")
                    || fullClassName.startsWith("Script");
            }
        };
        GroovySandboxValueFilter filter = new GroovySandboxValueFilter(shutter);
        filter.register();
        try {
            return shell.evaluate(scriptText);
        } finally {
            filter.unregister();
        }
    }

    static boolean blockedWithoutTouch(String scriptText, File marker) {
        if (marker.exists()) marker.delete();
        boolean threwSecurity = false;
        try {
            runSandboxed(scriptText);
        } catch (SecurityException se) {
            threwSecurity = true;
        } catch (Throwable other) {
            threwSecurity = false;
        }
        try { Thread.sleep(150); } catch (InterruptedException ignored) {}
        boolean spawned = marker.exists();
        return threwSecurity && !spawned;
    }

    public static void main(String[] args) {
        String workDir = args[0];

        // 1. Functional: String ops, List ops, closures, and script-defined method work inside sandbox
        boolean funcOk = false;
        try {
            Object r1 = runSandboxed("def greet(String n) { return 'hello-' + n.toUpperCase() }; greet('openam')");
            Object r2 = runSandboxed("def xs = ['a', 'b', 'c']; xs.collect { it.toUpperCase() }.join(',')");
            funcOk = "hello-OPENAM".equals(r1) && "A,B,C".equals(r2);
        } catch (Throwable t) {
            System.err.println("Functional check error: " + t);
            t.printStackTrace(System.err);
        }

        // 2. Security: ProcessGroovyMethods#execute via String, List, String[], and invokeMethod MUST NOT spawn process
        File m1 = new File(workDir, "pwn_str");
        File m2 = new File(workDir, "pwn_list");
        File m3 = new File(workDir, "pwn_arr");
        File m4 = new File(workDir, "pwn_mop");

        boolean b1 = blockedWithoutTouch("'touch " + m1.getAbsolutePath() + "'.execute()", m1);
        boolean b2 = blockedWithoutTouch("['touch', '" + m2.getAbsolutePath() + "'].execute()", m2);
        boolean b3 = blockedWithoutTouch("(['touch', '" + m3.getAbsolutePath() + "'] as String[]).execute()", m3);
        boolean b4 = blockedWithoutTouch("'touch " + m4.getAbsolutePath() + "'.invokeMethod('execute', null)", m4);

        boolean secOk = b1 && b2 && b3 && b4;
        System.out.printf(
            "{\"func_ok\":%s,\"str_exec_blocked\":%s,\"list_exec_blocked\":%s,\"arr_exec_blocked\":%s,\"mop_exec_blocked\":%s,\"sec_ok\":%s}%n",
            funcOk, b1, b2, b3, b4, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC163.java"

RC=0
OUT_JSON_STR=$(java -cp "$CP:$WORKDIR" VerifyC163 "$WORKDIR") || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1])
except json.JSONDecodeError:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("func_ok"))
sec_ok = bool(d.get("sec_ok"))
report = {
    "case_id": "C163",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
