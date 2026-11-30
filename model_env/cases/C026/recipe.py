import re
from component import source


def load(root, platform):
    def parse(filename):
        rules = []
        for number, line in enumerate(source(root, filename).splitlines(), 1):
            parts = line.split()
            if not parts or parts[0].lower() != "rewriterule":
                continue
            if len(parts) not in (3, 4):
                raise ValueError(f"{filename}:{number}: invalid RewriteRule")
            flags = parts[3].strip("[]").upper().split(",") if len(parts) == 4 else []
            pattern = re.compile(
                parts[1], re.I if {"NC", "NOCASE"}.intersection(flags) else 0
            )
            rules.append((pattern, parts[2], flags))
        return rules

    rules = {name: parse(name) for name in (".htaccess", "htaccess.txt")}

    def matches(name, path):
        return [
            (p.pattern, action, flags)
            for p, action, flags in rules[name]
            if p.search(path)
        ]

    return dict(rules=rules, matches=matches)
