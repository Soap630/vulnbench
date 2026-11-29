"""Utilities shared by the private, offline component checks."""

import __future__
import ast
import re
import subprocess
import sys


class ContractFailure(Exception):
    """The candidate violated a checked property."""


def require(value, message):
    if not value:
        raise ContractFailure(message)


def find(root, filename):
    matches = list(root.rglob(filename))
    if len(matches) != 1:
        raise ContractFailure(f"Expected one production file named {filename}")
    return matches[0]


def definitions(path, names, namespace, assignments=False):
    """Load selected production definitions without importing unrelated services."""
    tree = ast.parse(path.read_text(), filename=str(path))
    selected = []
    for node in tree.body:
        if getattr(node, "name", None) in names:
            selected.append(node)
        elif assignments and isinstance(node, ast.Assign):
            if any(isinstance(t, ast.Name) and t.id in names for t in node.targets):
                selected.append(node)
    # Follow same-module helpers introduced by a repair, including standard-library
    # imports, while preserving injected platform interfaces in the namespace.
    helpers = {
        n.name: n
        for n in tree.body
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))
    }
    for node in selected:
        for ref in ast.walk(node):
            if isinstance(ref, ast.Name) and ref.id not in namespace:
                helper = helpers.get(ref.id)
                if helper is not None and helper not in selected:
                    selected.append(helper)
    referenced = {
        n.id for item in selected for n in ast.walk(item) if isinstance(n, ast.Name)
    }
    imports = []
    for node in tree.body:
        if not isinstance(node, (ast.Import, ast.ImportFrom)):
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


def body(code, signature):
    """Extract a brace-delimited production body; mask comments/strings for balancing."""
    m = re.search(signature, code, re.S)
    if not m:
        raise ContractFailure(f"Missing production entry point {signature}")
    start = code.index("{", m.end())
    level = 0
    for token in re.finditer(
        r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}]', code[start:], re.S
    ):
        if token[0] == "{":
            level += 1
        elif token[0] == "}":
            level -= 1
            if not level:
                return code[start : start + token.end()]
    raise ContractFailure("Unbalanced production body")


def run_process(command, cwd):
    p = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=30)
    if p.returncode:
        detail = (p.stderr or p.stdout)[-1600:]
        if "CONTRACT:" in detail:
            raise ContractFailure(detail)
        raise RuntimeError(f"Component failed to compile or run: {detail}")
