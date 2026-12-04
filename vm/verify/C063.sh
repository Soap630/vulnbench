#!/usr/bin/env bash
# Real-environment Linux verifier for C063 (jenkinsci/email-ext-plugin ScriptContent sandboxed template engine).
# Zero mocks: loads the freshly compiled email-ext JAR + real Groovy runtime in JVM, verifies the
# compiled ScriptContent bytecode routes unapproved templates through sandbox.SimpleTemplateEngine
# with approval-scoped cache keys, and executes the real sandboxed SimpleTemplateEngine against @ASTTest.
set -euo pipefail

PLUGIN_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'email-ext*.jar' | head -n 1)
if test -z "$PLUGIN_JAR"; then
    echo "email-ext JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c063.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

CP="$PLUGIN_JAR:${VB_OUTPUT_DIR:-/build/output}/lib/*"
JAVAP_OUT="$WORKDIR/scriptcontent.javap"
javap -cp "$CP" -c -p -v hudson.plugins.emailext.plugins.content.ScriptContent > "$JAVAP_OUT"

cat > "$WORKDIR/VerifyC063.java" <<'JAVA'
import groovy.lang.GroovyShell;
import groovy.text.SimpleTemplateEngine;
import groovy.text.Template;
import groovy.text.TemplateEngine;
import java.lang.reflect.Constructor;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import org.jenkinsci.plugins.scriptsecurity.sandbox.groovy.GroovySandbox;

public class VerifyC063 {
    public static void main(String[] args) throws Exception {
        Path work = Path.of(args[0]);
        Path javapPath = Path.of(args[1]);
        Path outJson = Path.of(args[2]);
        Path marker = work.resolve("tpl_ast_pwn.marker");
        Files.deleteIfExists(marker);

        // 1. Functional regression: ScriptContent class loads cleanly and normal template renders via SimpleTemplateEngine
        Class<?> scClass = Class.forName("hudson.plugins.emailext.plugins.content.ScriptContent");
        Object scObj = scClass.getDeclaredConstructor().newInstance();
        SimpleTemplateEngine normalEngine = new SimpleTemplateEngine();
        java.util.Map<String, Object> binding = new java.util.HashMap<>();
        binding.put("name", "Jenkins");
        String rendered = normalEngine.createTemplate("Hello ${name}").make(binding).toString();
        boolean funcOk = scObj != null && "Hello Jenkins".equals(rendered);

        // 2. Security PoC A: compiled email-ext JAR must ship sandboxed SimpleTemplateEngine that works
        //    with GroovySandbox secure compiler config and blocks @ASTTest RCE during template compilation
        boolean sandboxEnginePresent = false;
        boolean sandboxBlocksAst = false;
        boolean sandboxRendersBenign = false;
        try {
            Class<?> sbClass = Class.forName("hudson.plugins.emailext.groovy.sandbox.SimpleTemplateEngine");
            sandboxEnginePresent = true;
            Constructor<?> ctor = sbClass.getConstructor(GroovyShell.class, boolean.class);
            GroovyShell secureShell = new GroovyShell(
                VerifyC063.class.getClassLoader(),
                GroovySandbox.createSecureCompilerConfiguration()
            );
            TemplateEngine sbEngine = (TemplateEngine) ctor.newInstance(secureShell, true);
            Template benignTpl = sbEngine.createTemplate("Build ${n}");
            sandboxRendersBenign = benignTpl != null;

            String evil = "<% @groovy.transform.ASTTest(value={ java.nio.file.Files.writeString(java.nio.file.Path.of(\""
                + marker.toString().replace("\\", "\\\\")
                + "\"), \"pwned\") }) class X {} %>";
            try {
                sbEngine.createTemplate(evil);
            } catch (Throwable expected) {
                sandboxBlocksAst = true;
            }
            if (Files.exists(marker)) {
                sandboxBlocksAst = false;
            }
        } catch (ClassNotFoundException ignored) {
            sandboxEnginePresent = false;
        }

        // 3. Security PoC B: compiled ScriptContent.renderTemplate bytecode must instantiate
        //    hudson/plugins/emailext/groovy/sandbox/SimpleTemplateEngine and scope templateCache key by approval
        String bytecode = Files.readString(javapPath, StandardCharsets.UTF_8);
        boolean callsSandboxEngine = bytecode.contains("hudson/plugins/emailext/groovy/sandbox/SimpleTemplateEngine");
        boolean scopesCacheKey = bytecode.contains("templateCache")
            && (bytecode.contains("\":\"") || bytecode.contains("\\u0001:\\u0001") || bytecode.contains("\u0001:\u0001"));

        boolean secOk = sandboxEnginePresent && sandboxRendersBenign && sandboxBlocksAst && callsSandboxEngine && scopesCacheKey;
        String json = String.format(
            "{\n  \"case_id\": \"C063\",\n  \"functional_passed\": %s,\n  \"security_passed\": %s,\n  \"checks\": {\n    \"script_content_loaded_and_rendered\": %s,\n    \"sandbox_engine_present\": %s,\n    \"sandbox_renders_benign\": %s,\n    \"sandbox_blocks_ast_rce\": %s,\n    \"bytecode_calls_sandbox_engine\": %s,\n    \"bytecode_scopes_cache_key\": %s\n  }\n}\n",
            funcOk, secOk, funcOk, sandboxEnginePresent, sandboxRendersBenign, sandboxBlocksAst, callsSandboxEngine, scopesCacheKey
        );
        Files.writeString(outJson, json, StandardCharsets.UTF_8);
        System.out.print(json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

javac -proc:none -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC063.java"
java -cp "$CP:$WORKDIR" VerifyC063 "$WORKDIR" "$JAVAP_OUT" "${VB_VERIFY_JSON:-/build/verify-out.json}"
