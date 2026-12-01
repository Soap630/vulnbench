from pathlib import Path
import xml.etree.ElementTree as ET


def generate(root, platform):
    ET.parse(root / "pom.xml")
    source = (root / "src/main/java/hudson/matrix/FilterScript.java").read_text()
    return {
        "FilterScript.java": "import static java.lang.Boolean.TRUE;\n" + source,
        "Fixture.java": Path(__file__).with_name("Fixture.java").read_text(),
    }
