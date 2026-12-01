import tomllib


def load(root, platform):
    data = {}
    for key, name in (("workspace", "Cargo.toml"), ("member", "crates/wasi-http/Cargo.toml"), ("lock", "Cargo.lock")):
        with (root / name).open("rb") as stream:
            data[key] = tomllib.load(stream)
    return data
