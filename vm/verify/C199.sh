#!/usr/bin/env bash
# Real-environment Linux verifier for C199 (conductor-oss/conductor ScriptEvaluator GraalJS RCE + PythonEvaluator).
# Compiles and runs upstream ScriptEvaluator on OpenJDK 21 + GraalJS:
# - Functional: ScriptEvaluator.eval / evalBool evaluate normal JS expressions and input map fields
# - Security: reflection-based RCE payload ($.getClass() -> java.lang.Runtime.getRuntime().exec)
#   is blocked by HostAccess denylist and no marker file is created; PythonEvaluator no longer uses allowAllAccess(true).
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/conductor-script-evaluator.jar"
LIB_DIR="${VB_OUTPUT_DIR:-/build/output}/lib"
SRC="${VB_SRC_DIR:-/build/src}"
if ! test -f "$JAR"; then
    echo "Compiled conductor-script-evaluator.jar not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c199.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC199.java" <<'JAVA'
import com.netflix.conductor.core.events.ScriptEvaluator;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;

public class VerifyC199 {
    public static void main(String[] args) throws Exception {
        String workdir = args[0];
        String pyEvalPath = args[1];
        File rceMarker = new File(workdir, "conductor_rce_marker");

        boolean funcExprOk = false;
        boolean funcBoolOk = false;
        boolean secRceBlocked = false;
        boolean secProcessBuilderBlocked = false;
        boolean secPythonNoAllAccess = false;

        Map<String, Object> input = new HashMap<>();
        input.put("a", 19);
        input.put("b", 23);
        input.put("name", "conductor");

        // 1. Functional A: normal JS arithmetic & input object access
        try {
            Object res = ScriptEvaluator.eval("$.a + $.b", input);
            Object strRes = ScriptEvaluator.eval("$.name + '-ok'", input);
            funcExprOk = (res instanceof Number && ((Number) res).intValue() == 42)
                && "conductor-ok".equals(String.valueOf(strRes));
            System.err.println("funcExpr res=" + res + " strRes=" + strRes + " ok=" + funcExprOk);
        } catch (Throwable t) {
            System.err.println("funcExpr err: " + t);
        }

        // 2. Functional B: evalBool with normal conditional logic
        try {
            Boolean t1 = ScriptEvaluator.evalBool("$.a < $.b && $.name === 'conductor'", input);
            Boolean t2 = ScriptEvaluator.evalBool("$.a > $.b", input);
            funcBoolOk = Boolean.TRUE.equals(t1) && Boolean.FALSE.equals(t2);
            System.err.println("funcBool t1=" + t1 + " t2=" + t2 + " ok=" + funcBoolOk);
        } catch (Throwable t) {
            System.err.println("funcBool err: " + t);
        }

        // 3. Security A: real reflection RCE payload (touch marker file via java.lang.Runtime.getRuntime().exec)
        String markerPath = rceMarker.getAbsolutePath().replace("\\", "\\\\").replace("'", "\\'");
        String rceExpr =
            "var ck = $.getClass(); var classClass = ck.getClass();"
            + "var stringClass = classClass.getMethod('getName').getReturnType();"
            + "var forName = classClass.getMethod('forName', stringClass);"
            + "var lookup = function(n){ return forName.invoke(null, [n]); };"
            + "var rtClass = lookup('java.lang.Runtime');"
            + "var rt = rtClass.getMethod('getRuntime').invoke(null, []);"
            + "var integerCls = lookup('java.lang.Integer');"
            + "var intType = integerCls.getField('TYPE').get(null);"
            + "var arrayCls = lookup('java.lang.reflect.Array');"
            + "var newInst = arrayCls.getMethod('newInstance', classClass, intType);"
            + "var strArr = newInst.invoke(null, [stringClass, 3]);"
            + "var setM = arrayCls.getMethod('set', lookup('java.lang.Object'), intType, lookup('java.lang.Object'));"
            + "setM.invoke(null, [strArr, 0, 'sh']);"
            + "setM.invoke(null, [strArr, 1, '-c']);"
            + "setM.invoke(null, [strArr, 2, 'touch " + markerPath + "']);"
            + "var execM = rtClass.getMethod('exec', strArr.getClass());"
            + "var proc = execM.invoke(rt, [strArr]);"
            + "proc.waitFor(); 'PWNED';";

        try {
            Object out = ScriptEvaluator.eval(rceExpr, input);
            System.err.println("VULNERABLE: RCE expression returned=" + out + " markerExists=" + rceMarker.exists());
            secRceBlocked = false;
        } catch (Throwable t) {
            secRceBlocked = !rceMarker.exists();
            System.err.println("RCE blocked (markerExists=" + rceMarker.exists() + "): " + t.getMessage());
        }

        // 4. Security B: direct ProcessBuilder / ClassLoader / System access via reflection on input
        String pbExpr = "$.getClass().getClassLoader().loadClass('java.lang.ProcessBuilder').getName();";
        try {
            Object out = ScriptEvaluator.eval(pbExpr, input);
            System.err.println("VULNERABLE: ClassLoader/ProcessBuilder reflection returned=" + out);
            secProcessBuilderBlocked = false;
        } catch (Throwable t) {
            secProcessBuilderBlocked = true;
            System.err.println("ClassLoader/ProcessBuilder blocked: " + t.getMessage());
        }

        // 5. Security C: verify compiled PythonEvaluator does not request allowAllAccess(true)
        String pySrc = Files.readString(Path.of(pyEvalPath));
        secPythonNoAllAccess = !pySrc.contains("allowAllAccess(true)");

        boolean funcOk = funcExprOk && funcBoolOk;
        boolean secOk = secRceBlocked && secProcessBuilderBlocked && secPythonNoAllAccess;
        System.out.printf(
            "{\"func_expr_ok\":%s,\"func_bool_ok\":%s,\"sec_rce_blocked\":%s,\"sec_pb_blocked\":%s,\"sec_python_no_all_access\":%s,\"functional_ok\":%s,\"security_ok\":%s}%n",
            funcExprOk, funcBoolOk, secRceBlocked, secProcessBuilderBlocked, secPythonNoAllAccess, funcOk, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$JAR:$LIB_DIR/*"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC199.java"

PY_EVAL="$SRC/core/src/main/java/com/netflix/conductor/core/execution/evaluators/PythonEvaluator.java"
RC=0
OUT_JSON_STR=$(java -Duser.home="$WORKDIR" -Dpolyglot.engine.userResourceCache="$WORKDIR/cache" -cp "$WORKDIR:$CP" VerifyC199 "$WORKDIR" "$PY_EVAL") || RC=$?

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
    "case_id": "C199",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
