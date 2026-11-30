from component import source


def generate(root, platform):
    text = source(root, "fs.rs")
    start = text.index("let require_literal_leading_dot =")
    assignment = text[start : text.index("};", start) + 2]

    conditional = assignment.replace("cfg(unix)", "cfg(fixture_unix)").replace(
        "cfg(windows)", "cfg(fixture_windows)"
    )
    code = "enum FsAllowlistScope {Scope {require_literal_leading_dot: Option<bool>},Other}\n"
    code += (
        "fn option(scope: &FsAllowlistScope)->bool {"
        + conditional
        + "\nrequire_literal_leading_dot}"
    )
    return {"component.rs": code}
