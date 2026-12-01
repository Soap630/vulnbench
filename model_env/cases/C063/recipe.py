from pathlib import Path


def generate(root, platform):
    component = (root / "src/main/java/hudson/plugins/emailext/plugins/content/ScriptContent.java").read_text()
    fixture = Path(__file__).with_name("Renderer.java").read_text()
    return {
        "Renderer.java": fixture.replace("/* production cache */", component),
        "fixture/Template.java": "package fixture; public record Template(String text, String mode) {}",
        "fixture/TemplateEngine.java": """package fixture;
public interface TemplateEngine { Template createTemplate(String text); }
""",
        "hudson/plugins/emailext/groovy/sandbox/SimpleTemplateEngine.java": """package hudson.plugins.emailext.groovy.sandbox;
import fixture.*;
public class SimpleTemplateEngine implements TemplateEngine {
    private final boolean restricted;
    public SimpleTemplateEngine(Object shell, boolean restricted) { this.restricted = restricted; }
    public Template createTemplate(String text) { return new Template(text, restricted ? "restricted" : "ordinary"); }
}
""",
    }
