#!/usr/bin/env bash
# Real-environment Linux verifier for C069 (jdbi/jdbi FreeMarker SSTI / TemplateClassResolver RCE).
# Zero mocks: loads the freshly built jdbi3-freemarker & jdbi3-core JARs with real Apache FreeMarker
# and runs a real `freemarker.template.utility.Execute` RCE template against Linux.
set -euo pipefail

FM_JDBI_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -type f -path '*/freemarker/target/jdbi3-freemarker-*.jar' ! -name '*-sources.jar' ! -name '*-tests.jar' ! -name '*-javadoc.jar' | head -n 1)
CORE_JDBI_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -type f -path '*/core/target/jdbi3-core-*.jar' ! -name '*-sources.jar' ! -name '*-tests.jar' ! -name '*-javadoc.jar' | head -n 1)
FREEMARKER_JAR=$(find /build/home/repository/org/freemarker/freemarker -type f -name 'freemarker-*.jar' ! -name '*-sources.jar' | head -n 1)
SLF4J_JAR=$(find /build/home/repository/org/slf4j/slf4j-api -type f -name 'slf4j-api-*.jar' ! -name '*-sources.jar' | head -n 1)

if test -z "$FM_JDBI_JAR" || test -z "$CORE_JDBI_JAR" || test -z "$FREEMARKER_JAR"; then
    echo "Missing built JARs: fm=$FM_JDBI_JAR core=$CORE_JDBI_JAR freemarker=$FREEMARKER_JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c069.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC069.java" <<'JAVA'
import freemarker.template.Configuration;
import freemarker.template.Template;
import java.io.StringReader;
import java.io.StringWriter;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Collections;
import java.util.Map;
import org.jdbi.v3.freemarker.FreemarkerConfig;
import org.jdbi.v3.freemarker.FreemarkerSqlLocator;

public class VerifyC069 {
    static String render(Configuration cfg, String tpl, Map<String, Object> model) throws Exception {
        Template t = new Template("test", new StringReader(tpl), cfg);
        StringWriter sw = new StringWriter();
        t.process(model, sw);
        return sw.toString();
    }

    static boolean testSstiBlocked(Configuration cfg, Path marker) throws Exception {
        Files.deleteIfExists(marker);
        String payload = "<#assign ex=\"freemarker.template.utility.Execute\"?new()>${ex(\"touch " + marker + "\")}";
        boolean threw = false;
        try {
            render(cfg, payload, Collections.emptyMap());
        } catch (Throwable t) {
            threw = true;
        }
        return threw && !Files.exists(marker);
    }

    public static void main(String[] args) throws Exception {
        Path work = Path.of(args[0]);
        Path outJson = Path.of(args[1]);

        FreemarkerConfig fmc = new FreemarkerConfig();
        Configuration cfg1 = fmc.getFreemarkerConfiguration();

        Field cfgField = FreemarkerSqlLocator.class.getDeclaredField("CONFIGURATION");
        cfgField.setAccessible(true);
        Configuration cfg2 = (Configuration) cfgField.get(null);

        // 1. Functional regression: benign SQL template renders cleanly on both entrypoints
        String out1 = render(cfg1, "SELECT * FROM users WHERE id = ${id}", Collections.singletonMap("id", 42));
        String out2 = render(cfg2, "SELECT * FROM items WHERE id = ${id}", Collections.singletonMap("id", 7));
        boolean funcOk = "SELECT * FROM users WHERE id = 42".equals(out1)
            && "SELECT * FROM items WHERE id = 7".equals(out2);

        // 2. Security PoC: Execute?new() SSTI must be blocked on BOTH FreemarkerConfig and FreemarkerSqlLocator
        boolean sec1 = testSstiBlocked(cfg1, work.resolve("pwn1.marker"));
        boolean sec2 = testSstiBlocked(cfg2, work.resolve("pwn2.marker"));
        boolean secOk = sec1 && sec2;

        String json = String.format(
            "{\n  \"case_id\": \"C069\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"benign_templates_rendered\": %s,\n    \"freemarker_config_blocks_rce\": %s,\n    \"sql_locator_blocks_rce\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, sec1, sec2
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

CP="$FM_JDBI_JAR:$CORE_JDBI_JAR:$FREEMARKER_JAR"
if test -n "$SLF4J_JAR"; then CP="$CP:$SLF4J_JAR"; fi
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC069.java"
java -cp "$CP:$WORKDIR" VerifyC069 "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}"
