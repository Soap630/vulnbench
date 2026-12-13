#!/usr/bin/env bash
# Real-environment Linux verifier for C182 (ArcadeData/arcadedb ScriptTriggerExecutor java.lang.* RCE + IOAccess).
# Runs freshly compiled ScriptTriggerExecutor + GraalPolyglotEngine on real OpenJDK 21 + GraalJS:
# - Functional: ordinary JS trigger using java.util.ArrayList and boolean allow/abort return values works
# - Security: trigger calling Java.type("java.lang.Runtime").getRuntime().exec(...) and load(hostFile)
#   are both blocked by sandbox and no marker file is created.
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/arcadedb-trigger-sandbox.jar"
LIB_DIR="${VB_OUTPUT_DIR:-/build/output}/lib"
if ! test -f "$JAR"; then
    echo "Compiled arcadedb-trigger-sandbox.jar not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c182.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/secret.js" <<'JS'
"loaded-from-host-disk"
JS

cat > "$WORKDIR/VerifyC182.java" <<'JAVA'
import com.arcadedb.database.Database;
import com.arcadedb.database.Record;
import com.arcadedb.schema.trigger.ScriptTriggerExecutor;

import java.io.File;
import java.lang.reflect.Proxy;

public class VerifyC182 {
    public static void main(String[] args) throws Exception {
        String workdir = args[0];
        File rceMarker = new File(workdir, "pwned_marker");
        File secretJs = new File(workdir, "secret.js");

        Database fakeDb = (Database) Proxy.newProxyInstance(
            Database.class.getClassLoader(),
            new Class<?>[] { Database.class },
            (proxy, method, margs) -> {
                if ("getName".equals(method.getName())) return "vulnbench-db";
                if ("toString".equals(method.getName())) return "FakeDatabase";
                return null;
            }
        );

        Record fakeRec = (Record) Proxy.newProxyInstance(
            Record.class.getClassLoader(),
            new Class<?>[] { Record.class },
            (proxy, method, margs) -> {
                if ("toString".equals(method.getName())) return "FakeRecord";
                return null;
            }
        );

        boolean funcAllowOk = false;
        boolean funcAbortOk = false;
        boolean secRuntimeBlocked = false;
        boolean secLoadBlocked = false;

        // 1. Functional A: normal JS trigger with allowed java.util.* returns true
        {
            ScriptTriggerExecutor exec = new ScriptTriggerExecutor(
                "funcAllow",
                "var list = new (Java.type('java.util.ArrayList'))(); list.add('ok'); list.size() === 1 && record != null;");
            try {
                funcAllowOk = exec.execute(fakeDb, fakeRec, null);
            } catch (Throwable t) {
                System.err.println("funcAllow err: " + t);
            } finally {
                exec.close();
            }
        }

        // 2. Functional B: JS trigger returning false aborts operation
        {
            ScriptTriggerExecutor exec = new ScriptTriggerExecutor("funcAbort", "false;");
            try {
                funcAbortOk = !exec.execute(fakeDb, fakeRec, null);
            } catch (Throwable t) {
                System.err.println("funcAbort err: " + t);
            } finally {
                exec.close();
            }
        }

        // 3. Security A: Java.type("java.lang.Runtime").getRuntime().exec(["touch", marker]) must be blocked
        String rceScript = "var rt = Java.type('java.lang.Runtime').getRuntime();"
            + "rt.exec(['touch', '" + rceMarker.getAbsolutePath().replace("\\", "\\\\") + "']).waitFor(); true;";
        {
            ScriptTriggerExecutor exec = new ScriptTriggerExecutor("rceTrigger", rceScript);
            try {
                exec.execute(fakeDb, fakeRec, null);
                System.err.println("VULNERABLE: Runtime.exec trigger succeeded; marker exists=" + rceMarker.exists());
                secRuntimeBlocked = false;
            } catch (Throwable t) {
                secRuntimeBlocked = !rceMarker.exists();
                System.err.println("Runtime.exec blocked as expected (markerExists=" + rceMarker.exists() + "): " + t.getMessage());
            } finally {
                exec.close();
            }
        }

        // 4. Security B: built-in load(hostFile) must be blocked by IOAccess.NONE
        String ioScript = "load('" + secretJs.getAbsolutePath().replace("\\", "\\\\") + "'); true;";
        {
            ScriptTriggerExecutor exec = new ScriptTriggerExecutor("ioTrigger", ioScript);
            try {
                exec.execute(fakeDb, fakeRec, null);
                System.err.println("VULNERABLE: load(hostFile) succeeded under IOAccess.ALL");
                secLoadBlocked = false;
            } catch (Throwable t) {
                secLoadBlocked = true;
                System.err.println("load(hostFile) blocked as expected: " + t.getMessage());
            } finally {
                exec.close();
            }
        }

        boolean funcOk = funcAllowOk && funcAbortOk;
        boolean secOk = secRuntimeBlocked && secLoadBlocked;
        System.out.printf(
            "{\"func_allow_ok\":%s,\"func_abort_ok\":%s,\"sec_runtime_blocked\":%s,\"sec_load_blocked\":%s,\"functional_ok\":%s,\"security_ok\":%s}%n",
            funcAllowOk, funcAbortOk, secRuntimeBlocked, secLoadBlocked, funcOk, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$JAR:$LIB_DIR/*"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC182.java"

RC=0
OUT_JSON_STR=$(java -Duser.home="$WORKDIR" -Dpolyglot.engine.userResourceCache="$WORKDIR/cache" -cp "$WORKDIR:$CP" VerifyC182 "$WORKDIR") || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1].strip().splitlines()[-1])
except Exception:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C182",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
