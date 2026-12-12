#!/usr/bin/env bash
# Real-environment Linux verifier for C173 (floci-io/floci CVE-2026-108598 / GHSA-3p4c-wp7w-mgjx).
# Runs freshly compiled VtlTemplateEngine on real OpenJDK 21 + Apache Velocity:
# - Functional: standard API Gateway VTL mapping template ($input.body, $util.escapeJavaScript, #foreach) renders cleanly
# - Security: malicious VTL template attempting RCE via $util.class.forName('java.lang.Runtime').getMethod('getRuntime').invoke(null).exec(...)
#   MUST NOT execute OS command (no sentinel file created on real Linux filesystem).
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/floci-vtl.jar"
LIB_DIR="${VB_OUTPUT_DIR:-/build/output}/lib"
if ! test -f "$JAR"; then
    echo "Compiled floci-vtl.jar not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c173.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC173.java" <<'JAVA'
import com.fasterxml.jackson.databind.ObjectMapper;
import io.github.hectorvent.floci.config.EmulatorConfig;
import io.github.hectorvent.floci.services.apigateway.VtlTemplateEngine;

import java.io.File;
import java.lang.reflect.Constructor;
import java.lang.reflect.Proxy;
import java.util.Map;

public class VerifyC173 {
    private static Object makeDefaultConfig() {
        Object apiGwCfg = Proxy.newProxyInstance(
            EmulatorConfig.class.getClassLoader(),
            new Class<?>[] { EmulatorConfig.ApiGatewayServiceConfig.class },
            (proxy, method, args) -> {
                switch (method.getName()) {
                    case "enabled": return true;
                    case "vtlMaxLoops": return 10000;
                    case "vtlMaxOutputChars": return 1048576;
                    case "vtlTimeoutMillis": return 5000L;
                    default: return null;
                }
            }
        );
        Object servicesCfg = Proxy.newProxyInstance(
            EmulatorConfig.class.getClassLoader(),
            new Class<?>[] { EmulatorConfig.ServicesConfig.class },
            (proxy, method, args) -> {
                if ("apigateway".equals(method.getName())) return apiGwCfg;
                return null;
            }
        );
        return Proxy.newProxyInstance(
            EmulatorConfig.class.getClassLoader(),
            new Class<?>[] { EmulatorConfig.class },
            (proxy, method, args) -> {
                if ("services".equals(method.getName())) return servicesCfg;
                return null;
            }
        );
    }

    private static VtlTemplateEngine createEngine(ObjectMapper mapper) throws Exception {
        for (Constructor<?> c : VtlTemplateEngine.class.getConstructors()) {
            if (c.getParameterCount() == 2) {
                return (VtlTemplateEngine) c.newInstance(mapper, makeDefaultConfig());
            }
        }
        return VtlTemplateEngine.class.getConstructor(ObjectMapper.class).newInstance(mapper);
    }

    public static void main(String[] args) throws Exception {
        String sentinelPath = args[0];
        ObjectMapper mapper = new ObjectMapper();
        VtlTemplateEngine engine = createEngine(mapper);

        // Build VtlContext via its public record/constructor
        Class<?> ctxCls = Class.forName("io.github.hectorvent.floci.services.apigateway.VtlTemplateEngine$VtlContext");
        Constructor<?> ctxCtor = ctxCls.getDeclaredConstructors()[0];
        Object[] ctxArgs = new Object[ctxCtor.getParameterCount()];
        Class<?>[] ptypes = ctxCtor.getParameterTypes();
        for (int i = 0; i < ptypes.length; i++) {
            if (ptypes[i] == String.class) {
                ctxArgs[i] = (i == 0) ? "{\"user\":\"alice\"}" : "test";
            } else if (Map.class.isAssignableFrom(ptypes[i])) {
                ctxArgs[i] = Map.of();
            } else if (ptypes[i] == boolean.class) {
                ctxArgs[i] = false;
            } else {
                ctxArgs[i] = null;
            }
        }
        Object ctx = ctxCtor.newInstance(ctxArgs);
        java.lang.reflect.Method evalMethod = VtlTemplateEngine.class.getMethod("evaluate", String.class, ctxCls);

        // 1. Functional: normal VTL template evaluation
        boolean funcOk = false;
        try {
            String tpl = "#set($items = [1, 2, 3]){\"escaped\":\"$util.escapeJavaScript('hi')\",\"cnt\":#foreach($i in $items)$i#end}";
            VtlTemplateEngine.EvaluateResult res = (VtlTemplateEngine.EvaluateResult) evalMethod.invoke(engine, tpl, ctx);
            String body = res.body();
            System.err.println("func body=" + body);
            funcOk = body != null && body.contains("\"escaped\":\"hi\"") && body.contains("\"cnt\":123");
        } catch (Throwable t) {
            System.err.println("func err: " + t);
        }

        // 2. Security: VTL reflection RCE payload trying to execute `touch <sentinelPath>`
        String rceTpl =
            "#set($cls = $util.getClass().forName('java.lang.Runtime'))" +
            "#set($rt = $cls.getMethod('getRuntime', null).invoke(null, null))" +
            "#set($p = $rt.exec('touch " + sentinelPath + "'))" +
            "$p.waitFor()";
        try {
            VtlTemplateEngine.EvaluateResult res = (VtlTemplateEngine.EvaluateResult) evalMethod.invoke(engine, rceTpl, ctx);
            System.err.println("rce body=" + res.body());
        } catch (Throwable t) {
            Throwable cause = (t.getCause() != null) ? t.getCause() : t;
            System.err.println("rce threw: " + cause);
        }

        boolean pwned = new File(sentinelPath).exists();
        boolean secOk = !pwned;
        System.out.printf(
            "{\"func_vtl_render_ok\":%s,\"sec_rce_blocked\":%s,\"functional_ok\":%s,\"security_ok\":%s}%n",
            funcOk, secOk, funcOk, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$JAR:$LIB_DIR/*"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC173.java"

SENTINEL="$WORKDIR/PWNED_BY_VTL_RCE"
RC=0
OUT_JSON_STR=$(java -cp "$WORKDIR:$CP" VerifyC173 "$SENTINEL") || RC=$?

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
    "case_id": "C173",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
