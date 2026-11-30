from pathlib import Path
from component import source, body
import re

import ast, json


def generate(root, platform):
    schema = ast.parse(source(root, "convolution.py"))
    method = next(
        n
        for n in ast.walk(schema)
        if isinstance(n, ast.AsyncFunctionDef) and n.name == "convolution"
    )
    field = method.decorator_list[0].args[1].attr
    fields = ast.parse(source(root, "__init__.py"))
    assignment = next(
        n
        for n in ast.walk(fields)
        if isinstance(n, ast.Assign)
        and any(isinstance(t, ast.Name) and t.id == field for t in n.targets)
    )
    rule = next(
        v.value
        for k, v in zip(assignment.value.keys, assignment.value.values)
        if k.value == "regex"
    )
    part = body(source(root, "_convolution.c"), r"_convolution_apply\s*\([^)]*\)")
    end = re.search(r"if\s*\(\s*\(?\s*kernel_size\s*%", part)
    if not end:
        raise ValueError("Cannot locate the native shape-processing boundary")
    host = Path(__file__).with_name("adapters").joinpath("host.hpp").read_text()
    return {
        "component.hpp": host
        + part[: end.start()]
        + " return &dummy;}\nconst char* column_pattern="
        + json.dumps(rule)
        + ";"
    }
