from xml.etree import ElementTree
from component import find


def load(root, platform):
    document = ElementTree.parse(find(root, "plugin.xml"))
    ns = {"c": "http://apache.org/cordova/ns/plugins/1.0"}
    android = "{http://schemas.android.com/apk/res/android}"
    configs = document.findall("./c:platform[@name='android']/c:config-file", ns)
    activities, permissions = [], []
    for config in configs:
        if config.get("target", "").split("/")[-1] != "AndroidManifest.xml":
            continue
        if config.get("parent") in {"application", "/manifest/application"}:
            for entry in config.findall("c:activity", ns):
                activities.append(
                    {
                        k.removeprefix(android): v
                        for k, v in entry.attrib.items()
                        if k.startswith(android)
                    }
                )
        if config.get("parent") in {"/*", "/manifest"}:
            permissions.extend(
                e.get(android + "name") for e in config.findall("c:uses-permission", ns)
            )
    return dict(activities=activities, permissions=permissions)
