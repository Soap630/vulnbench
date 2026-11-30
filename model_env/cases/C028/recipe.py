from component import source


def load(root, platform):
    text = source(root, "allowOnlyOneInstallerInstance.nsh")

    def expand(defines=()):
        enabled = True
        levels = []
        lines = []
        for n, row in enumerate(text.splitlines(), 1):
            words = row.strip().split()
            if not words:
                continue
            op = words[0].lower()
            if op in {"!ifdef", "!ifndef", "!ifmacrodef", "!ifmacrondef"}:
                if len(words) != 2:
                    raise ValueError(f"line {n}: expected symbol")
                present = words[1] in defines
                active = not present if op in {"!ifndef", "!ifmacrondef"} else present
                levels.append((enabled, active))
                enabled = enabled and active
            elif op == "!else":
                if not levels:
                    raise ValueError(f"line {n}: unmatched !else")
                parent, active = levels[-1]
                enabled = parent and not active
            elif op == "!endif":
                if not levels:
                    raise ValueError(f"line {n}: unmatched !endif")
                enabled, _ = levels.pop()
            elif enabled:
                lines.append(row)
        if levels:
            raise ValueError("missing !endif")
        return lines

    expanded = expand(
        {"INSTALL_MODE_PER_ALL_USERS"} if platform == "all-users" else set()
    )
    return dict(lines=expanded, expand=expand)
