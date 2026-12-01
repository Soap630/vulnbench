import fnmatch
import ntpath
import posixpath
from types import SimpleNamespace


def load(root, platform):
    source = root / "tuf/api/_payload.py"
    namespace = {"Role": object}
    exec(compile(source.read_text(), source, "exec"), namespace)
    normalize = ntpath.normcase if platform == "windows" else posixpath.normcase
    namespace["fnmatch"] = SimpleNamespace(
        fnmatch=lambda value, pattern: fnmatch.fnmatchcase(normalize(value), normalize(pattern)),
        fnmatchcase=fnmatch.fnmatchcase,
    )

    def match(value, patterns=None, prefixes=None):
        role = namespace["DelegatedRole"]()
        role.paths = patterns
        role.path_hash_prefixes = prefixes
        return role.is_delegated_path(value)

    return {"match": match}
