from component import definitions, find

from pathlib import Path
import os


def load(root, platform):
    return definitions(
        find(root, "utils.py"),
        {"is_allowed_file", "abspath", "is_in_or_equal"},
        dict(Path=Path, os=os),
    )
