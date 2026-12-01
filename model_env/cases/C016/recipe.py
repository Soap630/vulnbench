import json
from pathlib import Path
import re

from component import body, definitions, find, source


def filter_class(root, native):
    env = definitions(find(root, "__init__.py"), {"BaseFilter", "filter_method"}, {})
    return definitions(
        find(root, "convolution.py"), {"Filter"}, {**env, "_convolution": native}
    )["Filter"]


def native_component(root):
    code = body(source(root, "_convolution.c"), r"_convolution_apply\s*\([^)]*\)")
    # Preserve all parameter and shape checks up to the first image operation.
    boundary = re.search(r"\bdouble\s*\*\s*\w+\s*=\s*normalize_kernel\s*\(", code)
    if not boundary:
        raise ValueError("Cannot locate the native kernel processing boundary")
    host = Path(__file__).with_name("adapters").joinpath("host.hpp").read_text()
    return host + code[: boundary.start()] + " return &dummy;}\n"


def generate(root, platform):
    cls = filter_class(root, None)
    field = cls.convolution.filter_data["params"][1]
    pattern = field["regex"] if isinstance(field, dict) else field
    return {
        "component.hpp": native_component(root)
        + "const char* column_pattern="
        + json.dumps(pattern)
        + ";"
    }
