"""Identify the grader for an unpacked release or a repository checkout."""

import re


def grader_image(root):
    batches = [1]
    for directory in (root / "reports", root):
        for path in directory.glob("acceptance-batch*.json"):
            match = re.fullmatch(r"acceptance-batch([1-9]\d*)\.json", path.name)
            if match and path.is_file():
                batches.append(int(match[1]))
    return f"vulnbench-repair:batch{max(batches)}"
