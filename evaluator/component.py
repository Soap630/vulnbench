"""Load standalone definitions from historical component snapshots."""

import __future__

import ast
import re
import sys


class ComponentError(ValueError):
    pass


def find(root, filename):
    matches = list(root.rglob(filename))
    if len(matches) != 1:
        raise ComponentError(f"Expected one production file named {filename}")
    return matches[0]


def definitions(path, names, namespace, assignments=False):
    """Load selected production definitions without importing unrelated services."""
    tree = ast.parse(path.read_text(), filename=str(path))
    bindings = {}
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            bindings[node.name] = node
        elif isinstance(node, (ast.Assign, ast.AnnAssign)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            for target in targets:
                if isinstance(target, ast.Name):
                    bindings[target.id] = node
    selected = [
        node
        for name, node in bindings.items()
        if name in names
        and (assignments or not isinstance(node, (ast.Assign, ast.AnnAssign)))
    ]
    for node in selected:
        for ref in ast.walk(node):
            if (
                isinstance(ref, ast.Name)
                and isinstance(ref.ctx, ast.Load)
                and ref.id not in namespace
            ):
                helper = bindings.get(ref.id)
                if helper is not None and helper not in selected:
                    selected.append(helper)
    referenced = {
        n.id for item in selected for n in ast.walk(item) if isinstance(n, ast.Name)
    }
    imports = []
    for node in tree.body:
        if not isinstance(node, (ast.Import, ast.ImportFrom)):
            continue
        if isinstance(node, ast.ImportFrom) and node.level:
            continue
        for alias in node.names:
            module = alias.name if isinstance(node, ast.Import) else node.module or ""
            bound = alias.asname or alias.name.split(".")[0]
            if (
                module.split(".")[0] in sys.stdlib_module_names
                and bound in referenced
                and bound not in namespace
            ):
                item = (
                    ast.Import(names=[alias])
                    if isinstance(node, ast.Import)
                    else ast.ImportFrom(
                        module=node.module, names=[alias], level=node.level
                    )
                )
                imports.append(ast.copy_location(item, node))
    tree.body = imports + [n for n in tree.body if n in selected]
    exec(
        compile(tree, str(path), "exec", __future__.annotations.compiler_flag),
        namespace,
    )
    return namespace


def source(root, filename):
    return find(root, filename).read_text(encoding="utf-8-sig")


BRACE_TOKENS = re.compile(
    r"//[^\n]*|/\*.*?\*/"
    r'|R"(?P<delimiter>[^\s()\\]{0,16})\(.*?\)(?P=delimiter)"'
    r'|r(?P<hashes>#*)".*?"(?P=hashes)'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\(?:x[0-9a-fA-F]+|u\{[^}]+\}|.)|[^'\\\n])'"
    r"|[{}]",
    re.S,
)


def body(code, signature):
    """Extract a brace-delimited production body; mask comments/strings for balancing."""
    m = re.search(signature, code, re.S)
    if not m:
        raise ComponentError(f"Missing production entry point {signature}")
    tokens = iter(BRACE_TOKENS.finditer(code, m.end()))
    for token in tokens:
        if token[0] == "{":
            start = token.start()
            break
    else:
        raise ComponentError("Missing production body")
    level = 1
    for token in tokens:
        if token[0] == "{":
            level += 1
        elif token[0] == "}":
            level -= 1
            if not level:
                return code[start : token.end()]
    raise ComponentError("Unbalanced production body")
