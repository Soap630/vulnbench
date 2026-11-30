from xml.etree import ElementTree as ET
from component import find
import re


def load(root, platform):
    pom = ET.parse(find(root, "pom.xml")).getroot()
    ns = {"m": pom.tag.split("}")[0][1:]}
    props = {
        p.tag.split("}")[-1]: p.text or "" for p in pom.findall("m:properties/*", ns)
    }
    deps = []
    for elem in pom.findall("m:dependencies/m:dependency", ns):
        d = {k.tag.split("}")[-1]: k.text for k in elem}
        if "version" in d:
            d["version"] = re.sub(
                r"\$\{([^}]+)\}", lambda m: props.get(m[1], m[0]), d["version"]
            )
        deps.append(d)
    return dict(dependencies=deps, properties=props)
