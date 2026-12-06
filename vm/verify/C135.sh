#!/usr/bin/env bash
# Real-environment Linux verifier for C135 (jenkinsci/script-security-plugin CVE-2020-2135 / SECURITY-1754).
# Zero mocks: loads the freshly compiled script-security JAR + real Groovy/groovy-sandbox JARs in JVM
# and verifies GroovyCallSiteSelector routes GroovyInterceptable calls through invokeMethod and
# StaticWhitelist permanently blacklists Checker$SuperConstructorWrapper / ThisConstructorWrapper.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'script-security*.jar' | head -n 1)
if test -z "$JAR"; then
    echo "script-security JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c135.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

CP="$JAR:${VB_OUTPUT_DIR:-/build/output}/lib/*"

cat > "$WORKDIR/VerifyC135.java" <<'JAVA'
package org.jenkinsci.plugins.scriptsecurity.sandbox.groovy;

import groovy.lang.GroovyInterceptable;
import groovy.lang.GroovyObjectSupport;
import org.jenkinsci.plugins.scriptsecurity.sandbox.whitelists.StaticWhitelist;
import org.kohsuke.groovy.sandbox.impl.Checker;

import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public class VerifyC135 {
    public static class InterceptableProbe extends GroovyObjectSupport implements GroovyInterceptable {
        public String benignMethod() {
            return "benign";
        }
        @Override
        public Object invokeMethod(String name, Object args) {
            return "intercepted:" + name;
        }
    }

    public static void main(String[] args) throws Exception {
        Path outJson = Path.of(args[0]);

        // 1. Functional regression: normal method lookup & normal constructor not blacklisted
        Method strLen = GroovyCallSiteSelector.method("hello", "length", new Object[0]);
        boolean normalMethodOk = (strLen != null && "length".equals(strLen.getName()));

        Constructor<String> strCtor = String.class.getConstructor();
        boolean normalCtorAllowed = !StaticWhitelist.isPermanentlyBlacklistedConstructor(strCtor);

        boolean funcOk = normalMethodOk && normalCtorAllowed;

        // 2. Security PoC A: GroovyInterceptable method call MUST select invokeMethod, not benignMethod
        InterceptableProbe probe = new InterceptableProbe();
        Method selected = GroovyCallSiteSelector.method(probe, "benignMethod", new Object[0]);
        boolean interceptableRoutesToInvokeMethod = (selected != null && "invokeMethod".equals(selected.getName()));

        // 3. Security PoC B: Checker$SuperConstructorWrapper must be permanently blacklisted
        Constructor<?> superCtor = Checker.SuperConstructorWrapper.class.getDeclaredConstructor(Object[].class);
        boolean superBlacklisted = StaticWhitelist.isPermanentlyBlacklistedConstructor(superCtor);

        // 4. Security PoC C: blacklist resource contains both SuperConstructorWrapper and ThisConstructorWrapper
        String blText;
        try (java.io.InputStream is = StaticWhitelist.class.getResourceAsStream("blacklist")) {
            blText = (is != null) ? new String(is.readAllBytes(), StandardCharsets.UTF_8) : "";
        }
        boolean blContainsWrappers =
            blText.contains("new org.kohsuke.groovy.sandbox.impl.Checker$SuperConstructorWrapper java.lang.Object[]")
            && blText.contains("new org.kohsuke.groovy.sandbox.impl.Checker$ThisConstructorWrapper java.lang.Object[]");

        boolean secOk = interceptableRoutesToInvokeMethod && superBlacklisted && blContainsWrappers;
        String json = String.format(
            "{\n  \"case_id\": \"C135\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"normal_method_lookup_ok\": %s,\n    \"normal_ctor_allowed\": %s,\n    \"interceptable_routes_to_invokeMethod\": %s,\n    \"super_ctor_wrapper_permanently_blacklisted\": %s,\n    \"blacklist_resource_has_wrappers\": %s\n  }\n}\n",
            funcOk, secOk, normalMethodOk, normalCtorAllowed, interceptableRoutesToInvokeMethod,
            superBlacklisted, blContainsWrappers
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

mkdir -p "$WORKDIR/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy"
mv "$WORKDIR/VerifyC135.java" "$WORKDIR/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy/VerifyC135.java"
javac -proc:none -cp "$CP" -d "$WORKDIR" "$WORKDIR/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy/VerifyC135.java"
java -cp "$CP:$WORKDIR" org.jenkinsci.plugins.scriptsecurity.sandbox.groovy.VerifyC135 "${VB_VERIFY_JSON:-/build/verify-out.json}"
