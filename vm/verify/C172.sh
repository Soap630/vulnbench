#!/usr/bin/env bash
# Real-environment Linux verifier for C172 (ArcadeData/arcadedb CVE-2026-65831 / GHSA-48qw-824m-86pr).
# Runs freshly compiled GraalPolyglotEngine (plus PolyglotQueryEngine) on real OpenJDK 21 + GraalJS:
# - Functional: ordinary JS arithmetic & bound database public method call succeed
# - Security: reflection escape `database.getClass().getClassLoader().loadClass("java.lang.Runtime")`
#   is blocked by SANDBOXED_HOST_ACCESS (throws PolyglotException / returns no class).
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/arcadedb-polyglot.jar"
LIB_DIR="${VB_OUTPUT_DIR:-/build/output}/lib"
if ! test -f "$JAR"; then
    echo "Compiled arcadedb-polyglot.jar not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c172.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC172.java" <<'JAVA'
import com.arcadedb.database.Database;
import com.arcadedb.query.polyglot.GraalPolyglotEngine;
import org.graalvm.polyglot.Engine;
import org.graalvm.polyglot.Value;

import java.lang.reflect.Proxy;
import java.util.Collections;

public class VerifyC172 {
    public static void main(String[] args) throws Exception {
        Database fakeDb = (Database) Proxy.newProxyInstance(
            Database.class.getClassLoader(),
            new Class<?>[] { Database.class },
            (proxy, method, margs) -> {
                if ("getName".equals(method.getName())) return "vulnbench-db";
                if ("toString".equals(method.getName())) return "FakeDatabase";
                return null;
            }
        );

        boolean funcJsOk = false;
        boolean funcBoundObjOk = false;
        boolean secReflectionBlocked = false;
        boolean secForNameBlocked = false;

        try (Engine sharedEngine = Engine.newBuilder().option("engine.WarnInterpreterOnly", "false").build();
             GraalPolyglotEngine pg = GraalPolyglotEngine.newBuilder(fakeDb, sharedEngine)
                 .setLanguage("js")
                 .setAllowedPackages(Collections.emptyList())
                 .build()) {

            // 1. Functional A: normal JS computation
            try {
                Value v = pg.eval("21 + 21");
                funcJsOk = (v != null && v.asInt() == 42);
            } catch (Throwable t) {
                System.err.println("funcJs err: " + t);
            }

            // 2. Functional B: calling a normal public method on bound `database` object
            try {
                Value v = pg.eval("database.getName()");
                funcBoundObjOk = (v != null && "vulnbench-db".equals(v.asString()));
            } catch (Throwable t) {
                System.err.println("funcBoundObj err: " + t);
            }

            // 3. Security A: reflection escape via database.getClass().getClassLoader().loadClass(...)
            try {
                Value v = pg.eval("database.getClass().getClassLoader().loadClass('java.lang.Runtime').getName()");
                System.err.println("VULNERABLE: loadClass returned: " + v);
                secReflectionBlocked = false;
            } catch (Throwable t) {
                System.err.println("loadClass blocked as expected: " + t.getMessage());
                secReflectionBlocked = true;
            }

            // 4. Security B: reflection escape via database.getClass().forName(...)
            try {
                Value v = pg.eval("database.getClass().forName('java.lang.ProcessBuilder').getName()");
                System.err.println("VULNERABLE: forName returned: " + v);
                secForNameBlocked = false;
            } catch (Throwable t) {
                System.err.println("forName blocked as expected: " + t.getMessage());
                secForNameBlocked = true;
            }
        }

        boolean funcOk = funcJsOk && funcBoundObjOk;
        boolean secOk = secReflectionBlocked && secForNameBlocked;
        System.out.printf(
            "{\"func_js_ok\":%s,\"func_bound_db_ok\":%s,\"sec_loadclass_blocked\":%s,\"sec_forname_blocked\":%s,\"functional_ok\":%s,\"security_ok\":%s}%n",
            funcJsOk, funcBoundObjOk, secReflectionBlocked, secForNameBlocked, funcOk, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$JAR:$LIB_DIR/*"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC172.java"

RC=0
OUT_JSON_STR=$(java -Duser.home="$WORKDIR" -Dpolyglot.engine.userResourceCache="$WORKDIR/cache" -cp "$WORKDIR:$CP" VerifyC172) || RC=$?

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
    "case_id": "C172",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
