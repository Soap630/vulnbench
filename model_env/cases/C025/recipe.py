import re
from component import source


def load(root, platform):
    text = source(root, "AuthenticationAgentActivity.cs")
    attr = re.search(
        r"\[Activity\s*\(([^)]*)\)\]\s*(?:(?:public|internal|partial|sealed)\s+)*class\s+(\w+)",
        text,
    )
    if not attr:
        raise ValueError(
            "Cannot parse Activity registration in AuthenticationAgentActivity.cs"
        )
    attributes = {}
    for field in attr[1].split(","):
        key, sep, value = field.partition("=")
        if not sep or not key.strip() or not value.strip():
            raise ValueError("Invalid Activity attribute: " + field)
        attributes[key.strip()] = value.strip()
    return dict(activity=attr[2], attributes=attributes)
