from pathlib import Path


def generate(root, platform):
    source = (root / "src/main/java/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy/GroovySandbox.java").read_text()
    return {
        "GroovySandbox.java": "import java.util.*;\nimport groovy.grape.GrabAnnotationTransformation;\n" + source,
        "Fixture.java": Path(__file__).with_name("Fixture.java").read_text(),
        "groovy/grape/GrabAnnotationTransformation.java":
            "package groovy.grape; public class GrabAnnotationTransformation {}",
    }
