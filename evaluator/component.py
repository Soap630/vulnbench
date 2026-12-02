"""Load standalone definitions from historical component snapshots."""

import __future__

import ast
import re
import sys
import textwrap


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

    def bound_names(node):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            yield node.name
        elif isinstance(node, (ast.Assign, ast.AnnAssign)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            for target in targets:
                for bound in ast.walk(target):
                    if isinstance(bound, ast.Name) and isinstance(bound.ctx, ast.Store):
                        yield bound.id
        elif isinstance(node, (ast.If, ast.Try)):
            suites = [node.body, node.orelse]
            if isinstance(node, ast.Try):
                suites.extend(handler.body for handler in node.handlers)
                suites.append(node.finalbody)
            for suite in suites:
                for statement in suite:
                    yield from bound_names(statement)

    for node in tree.body:
        for name in bound_names(node):
            bindings[name] = node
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


def compile_fragment(path):
    """Compile an indented upstream excerpt, including an optional module import prelude."""
    text = path.read_text()
    try:
        return compile(textwrap.dedent(text), str(path), "exec")
    except IndentationError:
        lines = text.splitlines(keepends=True)
        for index, line in enumerate(lines):
            if line.strip() and not line.lstrip().startswith("#") and line[:1].isspace():
                prefix = "".join(lines[:index])
                if prefix.strip() and all(isinstance(n, (ast.Import, ast.ImportFrom))
                                          for n in ast.parse(prefix).body):
                    return compile(prefix + textwrap.dedent("".join(lines[index:])), str(path), "exec")
                break
        raise


def source(root, filename):
    return find(root, filename).read_text(encoding="utf-8-sig")


BRACE_TOKENS = re.compile(
    r"//[^\n]*|/\*.*?\*/"
    r'|"""(?:\\.|(?!""").)*?"""'
    r'|(?:u8|[uUL])?R"(?P<delimiter>[^\s()\\]{0,16})\(.*?\)(?P=delimiter)"'
    r'|b?r(?P<hashes>#*)".*?"(?P=hashes)'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\(?:x[0-9a-fA-F]+|u\{[^}]+\}|.)|[^'\\\n])'"
    r"|[{}]",
    re.S,
)


def body(code, signature):
    """Extract a brace-delimited production body; mask comments/strings for balancing."""
    # Keep offsets and line breaks so the returned body is the original source.
    masked = BRACE_TOKENS.sub(
        lambda t: t[0] if t[0] in ("{", "}") else re.sub(r"[^\n]", " ", t[0]), code
    )
    m = re.search(signature, masked, re.S)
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
