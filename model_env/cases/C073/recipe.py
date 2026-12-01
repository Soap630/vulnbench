import tomllib


def load(root, platform):
    result = {}
    for key, filename in (("workspace", "Cargo.toml"), ("lock", "Cargo.lock")):
        with (root / filename).open("rb") as stream:
            result[key] = tomllib.load(stream)
    return result
